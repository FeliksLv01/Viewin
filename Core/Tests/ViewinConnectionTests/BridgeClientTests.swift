import Foundation
import ViewinBridge
@testable import ViewinConnection
import XCTest

final class BridgeClientTests: XCTestCase {
  private func reply(_ request: BridgeRequest, response: BridgeReply, image: Data? = nil) throws -> BridgeClient.Result {
    let pipe = Pipe()
    try BridgeWire.write(JSONEncoder().encode(response), to: pipe.fileHandleForWriting)
    if let image { try BridgeWire.write(image, to: pipe.fileHandleForWriting) }
    try pipe.fileHandleForWriting.close()
    return try BridgeClient(.lookin).read(request: request, from: pipe.fileHandleForReading)
  }

  func testDiscoveryUsesBinaryFramesAndMatchesRequest() throws {
    let request = BridgeRequest(.discover(simulatorsOnly: false))
    let target = BridgeTarget(port: 47175, appName: "Demo", appId: "demo", deviceName: "Phone",
                              osVersion: "27", usbDeviceID: 42)
    let bytes = Data([0, 255, 10, 1])
    let result = try reply(request, response: BridgeReply(id: request.id, targets: [target],
      imageIds: [target.key + "/preview"]), image: bytes)
    XCTAssertEqual(result.targets.first?.screenshotPNG, bytes)
    XCTAssertEqual(result.targets.first?.usbDeviceID, 42)
    XCTAssertThrowsError(try reply(request, response: BridgeReply(id: UUID())))
    XCTAssertThrowsError(try reply(request, response: BridgeReply(id: request.id, imageIds: ["unknown"])))
  }

  func testTruncatedOrOversizedFrameFails() throws {
    for data in [Data([0, 0, 0, 3, 1]), Data([255, 255, 255, 255]), Data([0, 0, 0, 0])] {
      let pipe = Pipe()
      try pipe.fileHandleForWriting.write(contentsOf: data)
      try pipe.fileHandleForWriting.close()
      XCTAssertThrowsError(try BridgeWire.read(from: pipe.fileHandleForReading, limit: 128))
    }
  }

  @MainActor func testCancellationReapsWorker() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let script = dir.appendingPathComponent("worker")
    try "#!/bin/sh\necho $$ > \"$0.pid\"\nexec /bin/sleep 8\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    let client = BridgeClient(.lookin, executable: script)
    let task = Task { try await client.discover(simulatorsOnly: true) }
    defer { task.cancel() }
    let pidURL = script.appendingPathExtension("pid")
    for _ in 0..<100 where !FileManager.default.fileExists(atPath: pidURL.path) {
      try await Task.sleep(for: .milliseconds(20))
    }
    let pid = try XCTUnwrap(Int32(try String(contentsOf: pidURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
    let start = ContinuousClock.now
    task.cancel()
    do { _ = try await task.value; XCTFail("Expected cancellation") }
    catch { XCTAssertTrue(error is CancellationError) }
    XCTAssertLessThan(start.duration(to: .now), .seconds(2))
    XCTAssertEqual(kill(pid, 0), -1)
    XCTAssertEqual(errno, ESRCH)
  }
}
