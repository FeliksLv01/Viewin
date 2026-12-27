import Foundation
import ImageIO
import ViewinProtocol
import ViewinBridge

struct LookinSnapshot {
  private let tree: LookinTree
  private let started = Date().ISO8601Format()
  private(set) var tasks: [LookinImageTask] = []
  private var images: [String: Data] = [:]
  private var resources: [ImageResource] = []
  private var bytes = 0

  init(_ tree: LookinTree) throws {
    self.tree = tree
    guard !tree.roots.isEmpty else { throw CocoaError(.coderReadCorrupt) }
    var seen = Set<ObjectIdentifier>()
    var layers = Set<UInt64>()
    var stack = tree.roots.map { ($0, 0) }
    while let (item, depth) = stack.popLast() {
      guard depth <= 128, seen.insert(ObjectIdentifier(item)).inserted, seen.count <= 10_000,
        item.children.count <= 10_000
      else { throw CocoaError(.coderReadCorrupt) }
      stack.append(contentsOf: item.children.map { ($0, depth + 1) })
      guard item.capture, let oid = item.layer?.oid, oid > 0, layers.insert(oid).inserted,
        !item.bounds.isEmpty, item.bounds.width * item.bounds.height * tree.app.scale * tree.app.scale <= 16_777_216
      else { continue }
      if !item.children.isEmpty { tasks.append(.init(oid: oid, group: false)) }
      tasks.append(.init(oid: oid, group: true))
    }
  }

  mutating func addImage(_ data: Data?, for task: LookinImageTask) throws {
    guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = props[kCGImagePropertyPixelWidth] as? Int,
      let height = props[kCGImagePropertyPixelHeight] as? Int
    else { return }
    bytes += data.count
    guard bytes <= 256_000_000 else { throw CocoaError(.fileReadTooLarge) }
    let id = "\(task.oid)-\(task.group ? "group" : "solo")"
    images[id] = data
    resources.append(.init(id: id, path: "images/\(id).png", mimeType: "image/png", pixelWidth: width, pixelHeight: height))
  }

  func finish() throws -> BridgeCapture {
    let app = tree.app
    var nodes: [SnapshotNode] = []
    var windows: [SnapshotWindow] = []
    func visit(_ item: LookinItem, id: String, window: String, parent: String?, offset: CGPoint) {
      let frame = item.frame.offsetBy(dx: offset.x, dy: offset.y)
      let type = item.view?.name ?? item.layer?.name ?? "LookinDisplayItem"
      let children = item.children.indices.map { "\(id).\($0)" }
      let oid = item.layer?.oid ?? 0
      let solo = images["\(oid)-solo"] == nil ? nil : "\(oid)-solo"
      let group = images["\(oid)-group"] == nil ? nil : "\(oid)-group"
      var properties: [NodeProperty] = []
      func property(_ name: String, _ value: JSONValue) {
        properties.append(.init(id: name, title: name, value: value, availability: "available", reason: nil))
      }
      if let name = item.controller?.name { property("viewController", .string(name)) }
      if let name = item.layer?.name { property("layer", .string(name)) }
      if let address = (item.view ?? item.layer)?.address { property("address", .string(address)) }
      if let color = item.color { property("backgroundColor", .array(color.map { .number($0.doubleValue) })) }
      nodes.append(
        .init(
          id: id, windowId: window, parentId: parent, childIds: children,
          framework: "uikit", kind: parent == nil ? "window" : item.view == nil ? "layer" : "view",
          typeName: type, name: item.title ?? type, identifiers: [:],
          geometry: .init(
            localBounds: item.bounds.layoutRect, frameInWindow: frame.layoutRect,
            cornersInWindow: [
              .init(x: frame.minX, y: frame.minY), .init(x: frame.maxX, y: frame.minY),
              .init(x: frame.maxX, y: frame.maxY), .init(x: frame.minX, y: frame.maxY)
            ], clipInWindow: nil),
          visibility: .init(hidden: item.hidden, alpha: item.alpha),
          properties: [.init(id: "lookin", title: "Lookin", properties: properties)],
          sourceLocation: nil, imageId: children.isEmpty ? group : solo, groupImageId: group))
      if parent == nil {
        windows.append(
          .init(
            id: window, title: item.keyWindow ? "KeyWindow" : type,
            size: .init(width: frame.width, height: frame.height), unit: "pt", pixelsPerUnit: app.scale,
            rootNodeIds: [id], screenshotId: group ?? solo))
      }
      let next = CGPoint(x: frame.minX - item.bounds.minX, y: frame.minY - item.bounds.minY)
      for (child, key) in zip(item.children, children) {
        visit(child, id: key, window: window, parent: id, offset: next)
      }
    }
    for (index, root) in tree.roots.enumerated() {
      let id = "window-\(index)"
      visit(root, id: id, window: id, parent: nil, offset: CGPoint(x: -root.frame.minX, y: -root.frame.minY))
    }
    let end = Date().ISO8601Format()
    let snapshot = Snapshot(
      protocolVersion: .current, snapshotId: UUID().uuidString,
      sessionId: UUID().uuidString, capturedAt: end, source: "lookin",
      target: .init(
        platform: "ios", deviceId: "", deviceName: app.device, appId: app.bundle,
        appName: app.name, appVersion: "", osVersion: app.os, buildType: "unknown",
        frameworks: [.init(name: "LookinServer", version: nil)]),
      capabilities: [
        .init(name: "uikit.hierarchy", status: "supported", reason: nil),
        .init(name: "view.images", status: images.count == tasks.count ? "supported" : "partial", reason: nil)
      ],
      capture: .init(
        startedAt: started, completedAt: end, completeness: "partial",
        consistency: "bestEffort", warnings: [.init(code: "lookin", message: "LookinServer v7 · UIKit / CALayer", nodeId: nil)]),
      windows: windows, nodes: nodes, relations: [], images: resources)
    return BridgeCapture(snapshot: snapshot, images: images)
  }
}

private extension CGRect {
  var layoutRect: LayoutRect { .init(x: minX, y: minY, width: width, height: height) }
}
