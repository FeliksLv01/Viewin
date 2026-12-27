import Foundation

/// Only bundled providers can be launched. Never select an executable from device data.
public enum BridgeProvider: String, CaseIterable, Sendable {
  case lookin = "Lookin"

  package var executableName: String {
    switch self { case .lookin: "viewin-lookin-bridge" }
  }
  package var simulatorPorts: ClosedRange<UInt16> {
    switch self { case .lookin: 47164...47169 }
  }
  package var devicePorts: ClosedRange<UInt16> {
    switch self { case .lookin: 47175...47179 }
  }

  package func accepts(port: UInt16, usb: Int?) -> Bool {
    if let usb { return usb > 0 && devicePorts.contains(port) }
    return simulatorPorts.contains(port) || devicePorts.contains(port)
  }
}
