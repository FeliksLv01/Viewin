import Foundation
import ViewinBridge
import ViewinProtocol
import ViewinSnapshot
import ViewinTransport

struct BridgeClient: Sendable {
  let executable: URL
  let provider: BridgeProvider

  init(_ provider: BridgeProvider, executable: URL? = nil) {
    self.provider = provider
    self.executable = executable ?? Self.helperURL(provider.executableName)
  }

  static func discoverAll(simulatorsOnly: Bool) async -> [InspectionTarget] {
    await withTaskGroup(of: [InspectionTarget].self) { group in
      for provider in BridgeProvider.allCases {
        group.addTask {
          do { return try await BridgeClient(provider).discover(simulatorsOnly: simulatorsOnly) }
          catch is CancellationError { return [] }
          catch {
            let message = "\(provider.rawValue) bridge: \(error.localizedDescription)\n"
            try? FileHandle.standardError.write(contentsOf: Data(message.utf8))
            return []
          }
        }
      }
      var targets: [InspectionTarget] = []
      for await found in group { targets.append(contentsOf: found) }
      return targets
    }
  }

  private final class ModuleToken {}
  private static func helperURL(_ name: String) -> URL {
    let bundle = Bundle(for: ModuleToken.self)
    let directory: URL
    if bundle.bundleURL.pathExtension == "xctest" {
      directory = bundle.bundleURL.deletingLastPathComponent()
    } else if Bundle.main.bundleURL.pathExtension == "app" {
      directory = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
    } else {
      directory = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
        .resolvingSymlinksInPath().deletingLastPathComponent()
    }
    return directory.appendingPathComponent(name)
  }

  func discover(simulatorsOnly: Bool) async throws -> [InspectionTarget] {
    let result = try await run(.discover(simulatorsOnly: simulatorsOnly), timeout: 4)
    return result.targets
  }

  func probe(port: UInt16, usb: Int?, timeout: Double) async throws -> InspectionTarget {
    let result = try await run(.probe(port: port, usb: usb, timeout: timeout), timeout: timeout + 1)
    guard result.targets.count == 1, let target = result.targets.first,
          target.port == port, target.usbDeviceID == usb else { throw CocoaError(.coderReadCorrupt) }
    return target
  }

  func capture(_ target: InspectionTarget) async throws -> InspectionCapture {
    let route = BridgeTarget(port: target.port, appName: target.appName, appId: target.appId,
      deviceName: target.deviceName, osVersion: target.osVersion, usbDeviceID: target.usbDeviceID)
    let result = try await run(.capture(route), timeout: 35)
    guard let snapshot = result.snapshot, snapshot.target.appId == target.appId else {
      throw TransportError(L10n.text("采集响应缺少层级。"))
    }
    let document = try SnapshotDocument(data: JSONEncoder().encode(snapshot))
    return InspectionCapture(document: document, images: result.images)
  }

  struct Result: Sendable {
    let targets: [InspectionTarget]
    let snapshot: Snapshot?
    let images: [String: Data]
  }

  // FileHandle reads are blocking. Keep both off the main actor
  // and Swift's cooperative executor. Closing the child's pipes wakes a pending read.
  func run(_ operation: BridgeRequest.Operation, timeout: Double) async throws -> Result {
    let process = Process()
    process.executableURL = executable
    let input = Pipe(), output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.standardError
    let request = BridgeRequest(operation)
    try Task.checkCancellation()
    let exited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in exited.signal() }
    try process.run()
    let timer = Task {
      try await Task.sleep(for: .seconds(timeout))
      if process.isRunning { process.terminate() }
    }
    defer { timer.cancel() }
    let result: Swift.Result<Result, Error> = await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          let writer = input.fileHandleForWriting
          let reader = output.fileHandleForReading
          defer { try? reader.close(); try? writer.close() }
          do {
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            try BridgeWire.write(JSONEncoder().encode(request), to: writer)
            try writer.close()
            let result = try self.read(request: request, from: reader)
            guard exited.wait(timeout: .now() + 2) == .success else { throw CocoaError(.executableLoad) }
            if process.terminationStatus == 0 {
              continuation.resume(returning: .success(result))
            } else {
              continuation.resume(returning: .failure(CocoaError(.executableLoad)))
            }
          } catch {
            if process.isRunning { process.terminate() }
            _ = exited.wait(timeout: .now() + 2)
            continuation.resume(returning: .failure(error))
          }
        }
      }
    } onCancel: {
      if process.isRunning { process.terminate() }
    }
    try Task.checkCancellation()
    return try result.get()
  }

  func read(request: BridgeRequest, from reader: FileHandle) throws -> Result {
    let reply = try JSONDecoder().decode(BridgeReply.self, from: BridgeWire.read(from: reader, limit: 64_000_000))
    let response = reply.response
    guard response.service == InspectionWire.service, response.version == InspectionWire.version,
          response.id == request.id else { throw TransportError(L10n.text("Viewin 协议或请求标识不匹配。")) }
    if let error = response.error { throw TransportError(error) }
    let ids = Set(response.imageIds)
    guard ids.count == response.imageIds.count else { throw CocoaError(.coderReadCorrupt) }
    switch request.operation {
    case .capture:
      guard reply.targets.isEmpty, let snapshot = response.snapshot,
            ids == Set(snapshot.images.map(\.id)) else { throw CocoaError(.coderReadCorrupt) }
    case .discover, .probe:
      let previews = reply.targets.flatMap { [$0.key + "/icon", $0.key + "/preview"] }
      guard response.snapshot == nil, ids.isSubset(of: previews),
            reply.targets.allSatisfy({ provider.accepts(port: $0.port, usb: $0.usbDeviceID) }) else { throw CocoaError(.coderReadCorrupt) }
    }
    var images: [String: Data] = [:]
    var remaining = 256_000_000
    for id in response.imageIds {
      let data = try BridgeWire.read(from: reader, limit: remaining)
      remaining -= data.count
      images[id] = data
    }
    let targets = reply.targets.map { route in
      InspectionTarget(port: route.port, appName: route.appName, appId: route.appId,
        deviceName: route.deviceName, osVersion: route.osVersion,
        appIconPNG: images[route.key + "/icon"], screenshotPNG: images[route.key + "/preview"],
        bridge: provider, usbDeviceID: route.usbDeviceID)
    }
    return Result(targets: targets, snapshot: response.snapshot, images: images)
  }
}
