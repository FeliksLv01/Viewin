@testable import LookinBridge
import ViewinBridge
import Foundation
@testable import ViewinConnection
import ViewinSnapshot
import XCTest

final class LookinTests: XCTestCase {
  func testUSBDevicesWithSamePortStayDistinct() {
    let targets = [1, 2].map {
      InspectionTarget(
        port: 47175, appName: "Test", appId: "app", deviceName: "Phone",
        osVersion: "18", bridge: .lookin, usbDeviceID: $0)
    }
    XCTAssertNotEqual(targets[0].id, targets[1].id)
  }

  func testPingRejectsBackgroundAndUnknownProtocol() throws {
    func ping(_ version: Int, background: Bool) throws -> LookinResponse {
      let writer = NSKeyedArchiver(requiringSecureCoding: false)
      writer.setClassName("LookinConnectionResponseAttachment", for: PingFixture.self)
      writer.encode(PingFixture(version, background), forKey: NSKeyedArchiveRootObjectKey)
      writer.finishEncoding()
      return try LookinResponse.decode(writer.encodedData)
    }
    XCTAssertEqual(try ping(7, background: false).version, 7)
    XCTAssertThrowsError(try ping(8, background: false))
    XCTAssertThrowsError(try ping(7, background: true))
  }

  func testImagesRequestUsesServerClassNames() throws {
    let data = lookinArchive([LookinPackage([LookinImageTask(oid: 5, group: true)])])
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    let objects = try XCTUnwrap(plist?["$objects"] as? [Any]).compactMap { $0 as? [String: Any] }
    let names = objects.compactMap { $0["$classname"] as? String }
    XCTAssertTrue(names.contains("LookinStaticAsyncUpdateTask"))
    XCTAssertTrue(names.contains("LookinStaticAsyncUpdateTasksPackage"))
    XCTAssertEqual(objects.first { $0["taskType"] != nil }?["taskType"] as? Int, 2)
  }

  @MainActor func testLiveLookinDemo() async throws {
    guard let value = ProcessInfo.processInfo.environment["VIEWIN_LOOKIN_PORT"], let port = UInt16(value)
    else { throw XCTSkip("Set VIEWIN_LOOKIN_PORT with LookinDemoSwift in the foreground") }
    _ = try await LookinConnection.devices()
    let target = try await InspectionClient.target(port: port)
    XCTAssertEqual(target.bridge, .lookin)
    let capture = try await InspectionClient.capture(target)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".viewin")
    defer { try? FileManager.default.removeItem(at: file) }
    try SnapshotArchive.write(document: capture.document, images: capture.images, to: file)
    let saved = try SnapshotArchive.read(from: file)
    XCTAssertEqual(saved.document.snapshot, capture.document.snapshot)
    XCTAssertEqual(saved.images, capture.images)
    XCTAssertTrue(saved.document.snapshot.nodes.contains { $0.typeName == "UITextView" })
    let custom = try XCTUnwrap(saved.document.snapshot.nodes.first { $0.typeName.hasSuffix(".MyView") })
    XCTAssertNil(custom.imageId)
    XCTAssertNil(custom.groupImageId)
    XCTAssertEqual(custom.geometry?.frameInWindow.x, 20)
    XCTAssertNotNil(saved.document.snapshot.windows.first?.screenshotId)
  }
}

final class PingFixture: NSObject, NSCoding {
  let version: Int
  let background: Bool
  init(_ version: Int, _ background: Bool) {
    self.version = version
    self.background = background
  }
  required init?(coder: NSCoder) { nil }
  func encode(with coder: NSCoder) {
    coder.encode(version, forKey: "lookinServerVersion")
    coder.encode(background, forKey: "appIsInBackground")
    coder.encode(nil, forKey: "0")
  }
}
