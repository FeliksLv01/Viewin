import Foundation
import ViewinTransport

// Decode only the read-only subset we consume. Never instantiate arbitrary archived classes.
final class LookinResponse: NSObject, NSSecureCoding {
  static var supportsSecureCoding: Bool { true }
  func encode(with coder: NSCoder) {}
  let payload: Any?
  let version: Int
  let background: Bool
  required init?(coder: NSCoder) {
    version = coder.decodeInteger(forKey: "lookinServerVersion")
    background = coder.decodeBool(forKey: "appIsInBackground")
    payload = coder.decodeObject(of: [LookinApp.self, LookinTree.self, NSArray.self, LookinDetail.self], forKey: "0")
  }

  static func decode(_ data: Data) throws -> LookinResponse {
    let reader = try NSKeyedUnarchiver(forReadingFrom: data)
    reader.requiresSecureCoding = true
    reader.decodingFailurePolicy = .setErrorAndReturn
    defer { reader.finishDecoding() }
    reader.setClass(Self.self, forClassName: "LookinConnectionResponseAttachment")
    reader.setClass(LookinApp.self, forClassName: "LookinAppInfo")
    reader.setClass(LookinTree.self, forClassName: "LookinHierarchyInfo")
    reader.setClass(LookinItem.self, forClassName: "LookinDisplayItem")
    reader.setClass(LookinObject.self, forClassName: "LookinObject")
    reader.setClass(LookinDetail.self, forClassName: "LookinDisplayItemDetail")
    guard let response = reader.decodeObject(of: Self.self, forKey: NSKeyedArchiveRootObjectKey),
      reader.error == nil, response.version == 7
    else { throw CocoaError(.coderReadCorrupt) }
    guard !response.background else { throw TransportError("LookinServer: App is in the background.") }
    return response
  }
}

final class LookinApp: NSObject, NSSecureCoding {
  static var supportsSecureCoding: Bool { true }
  func encode(with coder: NSCoder) {}
  let name, bundle, device, os: String
  let scale: Double
  let icon, preview: Data?
  required init?(coder: NSCoder) {
    name = coder.decodeObject(of: NSString.self, forKey: "5") as String? ?? ""
    bundle = coder.decodeObject(of: NSString.self, forKey: "appBundleIdentifier") as String? ?? ""
    device = coder.decodeObject(of: NSString.self, forKey: "3") as String? ?? ""
    os = coder.decodeObject(of: NSString.self, forKey: "4") as String? ?? ""
    scale = coder.decodeDouble(forKey: "screenScale")
    icon = coder.decodeObject(of: NSData.self, forKey: "1") as Data?
    preview = coder.decodeObject(of: NSData.self, forKey: "2") as Data?
  }
}

final class LookinTree: NSObject, NSSecureCoding {
  static var supportsSecureCoding: Bool { true }
  func encode(with coder: NSCoder) {}
  let roots: [LookinItem]
  let app: LookinApp
  required init?(coder: NSCoder) {
    guard let app = coder.decodeObject(of: LookinApp.self, forKey: "2"),
      let items = coder.decodeObject(of: [NSArray.self, LookinItem.self], forKey: "1") as? [LookinItem]
    else { return nil }
    self.app = app
    roots = items
  }
}

final class LookinObject: NSObject, NSSecureCoding {
  static var supportsSecureCoding: Bool { true }
  func encode(with coder: NSCoder) {}
  let oid: UInt64
  let name: String?
  let address: String?
  required init?(coder: NSCoder) {
    oid = coder.decodeObject(of: NSNumber.self, forKey: "oid")?.uint64Value ?? 0
    name = (coder.decodeObject(of: [NSArray.self, NSString.self], forKey: "classChainList") as? [String])?.first
    address = coder.decodeObject(of: NSString.self, forKey: "memoryAddress") as String?
  }
}

final class LookinItem: NSObject, NSSecureCoding {
  static var supportsSecureCoding: Bool { true }
  func encode(with coder: NSCoder) {}
  let frame, bounds: CGRect
  let alpha: Double
  let hidden, capture, keyWindow: Bool
  let view, layer, controller: LookinObject?
  let children: [LookinItem]
  let title: String?
  let color: [NSNumber]?
  required init?(coder: NSCoder) {
    frame = coder.decodeRect(forKey: "frame")
    bounds = coder.decodeRect(forKey: "bounds")
    alpha = Double(coder.decodeFloat(forKey: "alpha"))
    hidden = coder.decodeBool(forKey: "hidden")
    capture = !coder.containsValue(forKey: "shouldCaptureImage") || coder.decodeBool(forKey: "shouldCaptureImage")
    keyWindow = coder.decodeBool(forKey: "representedAsKeyWindow")
    view = coder.decodeObject(of: LookinObject.self, forKey: "viewObject")
    layer = coder.decodeObject(of: LookinObject.self, forKey: "layerObject")
    controller = coder.decodeObject(of: LookinObject.self, forKey: "hostViewControllerObject")
    title = coder.decodeObject(of: NSString.self, forKey: "customDisplayTitle") as String?
    color = coder.decodeObject(of: [NSArray.self, NSNumber.self], forKey: "backgroundColor") as? [NSNumber]
    children = coder.decodeObject(of: [NSArray.self, LookinItem.self], forKey: "subitems") as? [LookinItem] ?? []
  }
}

final class LookinDetail: NSObject, NSSecureCoding {
  static var supportsSecureCoding: Bool { true }
  func encode(with coder: NSCoder) {}
  let oid: UInt64
  let solo, group: Data?
  required init?(coder: NSCoder) {
    oid = coder.decodeObject(of: NSNumber.self, forKey: "displayItemOid")?.uint64Value ?? 0
    solo = coder.decodeObject(of: NSData.self, forKey: "soloScreenshot") as Data?
    group = coder.decodeObject(of: NSData.self, forKey: "groupScreenshot") as Data?
  }
}

final class LookinImageTask: NSObject, NSCoding {
  let oid: UInt64
  let group: Bool
  init(oid: UInt64, group: Bool) {
    self.oid = oid
    self.group = group
  }
  required init?(coder: NSCoder) { nil }
  func encode(with coder: NSCoder) {
    coder.encode(NSNumber(value: oid), forKey: "oid")
    coder.encode(group ? 2 : 1, forKey: "taskType")
    coder.encode(2, forKey: "attrRequest") // screenshots only
  }
}

final class LookinPackage: NSObject, NSCoding {
  let tasks: [LookinImageTask]
  init(_ tasks: [LookinImageTask]) { self.tasks = tasks }
  required init?(coder: NSCoder) { nil }
  func encode(with coder: NSCoder) { coder.encode(tasks, forKey: "tasks") }
}

func lookinArchive(_ value: Any) -> Data {
  let writer = NSKeyedArchiver(requiringSecureCoding: false)
  writer.setClassName("LookinStaticAsyncUpdateTask", for: LookinImageTask.self)
  writer.setClassName("LookinStaticAsyncUpdateTasksPackage", for: LookinPackage.self)
  writer.encode(value, forKey: NSKeyedArchiveRootObjectKey)
  writer.finishEncoding()
  return writer.encodedData
}
