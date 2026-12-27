import ViewinBridge
import Foundation
import Network
import ViewinTransport

@MainActor enum LookinConnection {
  static func session<T: Sendable>(
    port: UInt16?, usb: Int?, timeout: TimeInterval,
    run: @MainActor (NWConnection) async throws -> T
  ) async throws -> T {
    let socket: NWConnection
    if usb != nil || port == nil {
      socket = NWConnection(to: .unix(path: "/var/run/usbmuxd"), using: .tcp)
    } else if let port, let endpoint = NWEndpoint.Port(rawValue: port) {
      socket = NWConnection(host: "127.0.0.1", port: endpoint, using: .tcp)
    } else {
      throw CocoaError(.coderInvalidValue)
    }
    let timer = Task {
      try? await Task.sleep(for: .seconds(timeout))
      if !Task.isCancelled { socket.cancel() }
    }
    defer {
      timer.cancel()
      socket.cancel()
    }
    return try await withTaskCancellationHandler {
      try Task.checkCancellation()
      socket.start(queue: .global(qos: .userInitiated))
      if let usb, let port {
        let response = try await mux(
          socket,
          [
            "MessageType": "Connect", "DeviceID": usb,
            "PortNumber": Int(port.bigEndian)
          ])
        if response["Number"] as? Int == 3 { throw NWError.posix(.ECONNREFUSED) }
        guard response["Number"] as? Int == 0 else { throw CocoaError(.fileReadUnknown) }
      }
      if port != nil { _ = try await request(socket, type: 200) }
      return try await run(socket)
    } onCancel: {
      socket.cancel()
    }
  }

  // usbmuxd uses little-endian plist envelopes, then becomes a transparent TCP stream.
  private static func mux(_ socket: NWConnection, _ fields: [String: Any]) async throws -> [String: Any] {
    var message = fields
    message["ProgName"] = "Viewin"
    message["ClientVersionString"] = "Viewin 1"
    message["kLibUSBMuxVersion"] = 3
    let data = try PropertyListSerialization.data(fromPropertyList: message, format: .xml, options: 0)
    let header: [UInt32] = [UInt32(data.count + 16), 1, 8, 1]
    try await socket.writeBytes(header.map(\.littleEndian).withUnsafeBytes { Data($0) } + data)
    let fields = try await words(socket).map(UInt32.init(littleEndian:))
    guard (17 ... 1_048_576).contains(fields[0]), fields.dropFirst() == [1, 8, 1],
      let reply = try PropertyListSerialization.propertyList(
        from: await socket.readBytes(Int(fields[0]) - 16), format: nil) as? [String: Any]
    else { throw CocoaError(.coderReadCorrupt) }
    return reply
  }

  static func devices() async throws -> [Int] {
    try await session(port: nil, usb: nil, timeout: 1) { socket in
      let reply = try await mux(socket, ["MessageType": "ListDevices"])
      let devices = reply["DeviceList"] as? [[String: Any]] ?? []
      return devices.compactMap { device in
        let properties = device["Properties"] as? [String: Any]
        return properties?["ConnectionType"] as? String == "USB" ? device["DeviceID"] as? Int : nil
      }
    }
  }

  private static func words(_ socket: NWConnection) async throws -> [UInt32] {
    try await socket.readBytes(16).withUnsafeBytes { buffer in
      (0 ..< 4).map { buffer.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
    }
  }

  private static func request(_ socket: NWConnection, type: UInt32, body: Data = Data()) async throws -> LookinResponse {
    let header: [UInt32] = [1, type, type, UInt32(body.count)]
    try await socket.writeBytes(header.map(\.bigEndian).withUnsafeBytes { Data($0) } + body)
    let response = try await words(socket).map(UInt32.init(bigEndian:))
    guard response.prefix(3) == header.prefix(3), (1 ... 128_000_000).contains(response[3])
    else { throw CocoaError(.coderReadCorrupt) }
    return try LookinResponse.decode(await socket.readBytes(Int(response[3])))
  }

  static func target(port: UInt16, usb: Int? = nil, timeout: TimeInterval) async throws -> BridgeTarget {
    try await session(port: port, usb: usb, timeout: timeout) { socket in
      let response = try await request(socket, type: 201, body: lookinArchive(["needImages": true]))
      guard let app = response.payload as? LookinApp, !app.name.isEmpty else { throw CocoaError(.coderReadCorrupt) }
      return BridgeTarget(
        port: port, appName: app.name, appId: app.bundle,
        deviceName: app.device, osVersion: app.os, appIconPNG: app.icon, screenshotPNG: app.preview,
        usbDeviceID: usb)
    }
  }

  static func capture(_ target: BridgeTarget) async throws -> BridgeCapture {
    // LookinServer closes its listener during discovery and rebinds on disconnect.
    for delay in [50, 150, 300] {
      do { return try await captureOnce(target) } catch NWError.posix(.ECONNREFUSED) { try await Task.sleep(for: .milliseconds(delay)) }
    }
    return try await captureOnce(target)
  }

  private static func captureOnce(_ target: BridgeTarget) async throws -> BridgeCapture {
    try await session(port: target.port, usb: target.usbDeviceID, timeout: 30) { socket in
      let response = try await request(socket, type: 202)
      guard let tree = response.payload as? LookinTree, tree.app.bundle == target.appId,
        tree.app.name == target.appName
      else { throw CocoaError(.coderReadCorrupt) }
      var snapshot = try LookinSnapshot(tree)
      for start in stride(from: 0, to: snapshot.tasks.count, by: 12) {
        let batch = Array(snapshot.tasks[start...].prefix(12))
        let result = try await request(socket, type: 203, body: lookinArchive([LookinPackage(batch)]))
        guard let details = result.payload as? [LookinDetail], details.count == batch.count
        else { throw CocoaError(.coderReadCorrupt) }
        for (detail, task) in zip(details, batch) {
          guard detail.oid == task.oid else { throw CocoaError(.coderReadCorrupt) }
          try snapshot.addImage(task.group ? detail.group : detail.solo, for: task)
        }
      }
      return try snapshot.finish()
    }
  }
}
