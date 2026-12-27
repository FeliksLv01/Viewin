import Foundation
import ViewinProtocol

// One request per process. The routing fields are local to the desktop bridge,
// so mobile SDKs only need the existing Viewin v1 snapshot and response types.
package struct BridgeTarget: Codable, Sendable {
  package let port: UInt16
  package let appName, appId, deviceName, osVersion: String
  package let usbDeviceID: Int?
  package var appIconPNG, screenshotPNG: Data?
  package var key: String { "\(usbDeviceID.map(String.init) ?? "local"):\(port)" }

  // Images travel in separate frames, even for discovery.
  enum CodingKeys: CodingKey { case port, appName, appId, deviceName, osVersion, usbDeviceID }

  package init(port: UInt16, appName: String, appId: String, deviceName: String, osVersion: String,
               appIconPNG: Data? = nil, screenshotPNG: Data? = nil, usbDeviceID: Int?) {
    self.port = port
    self.appName = appName
    self.appId = appId
    self.deviceName = deviceName
    self.osVersion = osVersion
    self.appIconPNG = appIconPNG
    self.screenshotPNG = screenshotPNG
    self.usbDeviceID = usbDeviceID
  }
}

package struct BridgeCapture: Sendable {
  package let snapshot: Snapshot
  package let images: [String: Data]
  package init(snapshot: Snapshot, images: [String: Data]) {
    self.snapshot = snapshot
    self.images = images
  }
}

package struct BridgeRequest: Codable, Sendable {
  package enum Operation: Codable, Sendable {
    case discover(simulatorsOnly: Bool)
    case probe(port: UInt16, usb: Int?, timeout: Double)
    case capture(BridgeTarget)
  }
  package let id: UUID
  package let operation: Operation
  package init(_ operation: Operation) { id = UUID(); self.operation = operation }
}

package struct BridgeReply: Codable, Sendable {
  package let response: InspectionResponse
  package let targets: [BridgeTarget]

  package init(id: UUID, targets: [BridgeTarget] = [], snapshot: Snapshot? = nil,
               imageIds: [String] = [], error: String? = nil) {
    response = InspectionResponse(id: id, snapshot: snapshot, imageIds: imageIds, error: error)
    self.targets = targets
  }
}

package enum BridgeWire {
  package static func write(_ data: Data, to handle: FileHandle) throws {
    guard (1...256_000_000).contains(data.count) else { throw CocoaError(.coderInvalidValue) }
    var size = UInt32(data.count).bigEndian
    try handle.write(contentsOf: withUnsafeBytes(of: &size) { Data($0) })
    try handle.write(contentsOf: data)
  }

  package static func read(from handle: FileHandle, limit: Int) throws -> Data {
    func exact(_ length: Int) throws -> Data {
      var data = Data()
      while data.count < length {
        guard let chunk = try handle.read(upToCount: min(length - data.count, 1_048_576)), !chunk.isEmpty
        else { throw CocoaError(.fileReadCorruptFile) }
        data.append(chunk)
      }
      return data
    }
    let count = try exact(4).reduce(0) { ($0 << 8) | Int($1) }
    guard count > 0, count <= limit else { throw CocoaError(.fileReadTooLarge) }
    return try exact(count)
  }
}
