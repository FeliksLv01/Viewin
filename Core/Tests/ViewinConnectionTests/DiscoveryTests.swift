import XCTest
@testable import ViewinConnection

@MainActor final class DiscoveryTests: XCTestCase {
  func testMacOSDescription() {
    func description(_ version: String) -> String {
      InspectionTarget(port: 48721, appName: "Test", appId: "test", deviceName: "Mac",
        osVersion: version, platform: "macos").osDescription
    }
    XCTAssertEqual(description("27.0.1"), "macOS 27.0.1")
    XCTAssertEqual(description(""), "macOS")
  }

  func testADBDiscoveryOnlyIncludesReadyAuthorizedDevices() {
    let output = "List of devices attached\nemulator-5554\tdevice\nphone\tunauthorized\noffline-phone\toffline\n10.0.0.2:5555 device product:example\n"
    XCTAssertEqual(AndroidBridge.readySerials(output), ["emulator-5554", "10.0.0.2:5555"])
  }

  func testProbesStartTogetherAndResultsAreSorted() async {
    let started = expectation(description: "Every probe starts before any finishes")
    started.expectedFulfillmentCount = 3
    var releases: [UInt16: CheckedContinuation<InspectionTarget?, Never>] = [:]
    var released = false
    let scan = Task {
      await InspectionClient.discover(ports: [3, 1, 2]) { port in
        guard !released else { return nil }
        return await withCheckedContinuation { continuation in
          releases[port] = continuation
          started.fulfill()
        }
      }
    }
    await fulfillment(of: [started], timeout: 1)
    released = true
    for port: UInt16 in [3, 2, 1] {
      releases[port]?.resume(returning: port == 2 ? nil : InspectionTarget(
        port: port, appName: "Test", appId: "test", deviceName: "Simulator", osVersion: "27"))
    }
    let targets = await scan.value
    XCTAssertEqual(targets.map(\.port), [1, 3])
  }
}
