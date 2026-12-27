import Foundation
import ViewinBridge

@main enum LookinHelper {
  @MainActor static func main() async throws {
    let input = try BridgeWire.read(from: .standardInput, limit: 65_536)
    let request = try JSONDecoder().decode(BridgeRequest.self, from: input)
    let result: (BridgeReply, [String: Data])
    do {
      result = try await handle(request)
    } catch {
      result = (BridgeReply(id: request.id, error: error.localizedDescription), [:])
    }
    try BridgeWire.write(JSONEncoder().encode(result.0), to: .standardOutput)
    for id in result.0.response.imageIds {
      guard let bytes = result.1[id] else { throw CocoaError(.coderInvalidValue) }
      try BridgeWire.write(bytes, to: .standardOutput)
    }
  }

  @MainActor static func handle(_ request: BridgeRequest) async throws -> (BridgeReply, [String: Data]) {
    let targets: [BridgeTarget]
    switch request.operation {
    case .discover(let simulatorsOnly):
      let devices = simulatorsOnly ? [] : (try? await LookinConnection.devices()) ?? []
      targets = await withTaskGroup(of: BridgeTarget?.self) { group in
        for port in BridgeProvider.lookin.simulatorPorts {
          group.addTask { try? await LookinConnection.target(port: port, timeout: 1) }
        }
        for device in devices.prefix(8) {
          for port in BridgeProvider.lookin.devicePorts {
            group.addTask { try? await LookinConnection.target(port: port, usb: device, timeout: 1.5) }
          }
        }
        var found: [BridgeTarget] = []
        for await target in group { if let target { found.append(target) } }
        return found.sorted { $0.key < $1.key }
      }
    case .probe(let port, let usb, let timeout):
      guard BridgeProvider.lookin.accepts(port: port, usb: usb), timeout > 0, timeout <= 60 else { throw CocoaError(.coderInvalidValue) }
      targets = [try await LookinConnection.target(port: port, usb: usb, timeout: timeout)]
    case .capture(let target):
      guard BridgeProvider.lookin.accepts(port: target.port, usb: target.usbDeviceID) else { throw CocoaError(.coderInvalidValue) }
      let capture = try await LookinConnection.capture(target)
      return (BridgeReply(id: request.id, snapshot: capture.snapshot,
                          imageIds: capture.snapshot.images.map(\.id)), capture.images)
    }
    var images: [String: Data] = [:]
    for target in targets {
      images[target.key + "/icon"] = target.appIconPNG
      images[target.key + "/preview"] = target.screenshotPNG
    }
    return (BridgeReply(id: request.id, targets: targets, imageIds: images.keys.sorted()), images)
  }
}
