import Foundation
import ViewinConnection
import ViewinSnapshot

@main struct CaptureCommand {
  @MainActor static func main() async {
    do {
      let args = Array(CommandLine.arguments.dropFirst())
      if args.contains("--help") {
        writeOutput(
          "viewin [--list] [--port PORT [--usb DEVICE_ID]] [--output FILE.viewin] [--format viewin|json]"
        )
        writeOutput(
          "Default: one .viewin snapshot. --format json exports a diagnostic JSON + images folder."
        )
        return
      }
      let format =
        args.firstIndex(of: "--format").flatMap {
          $0 + 1 < args.count ? args[$0 + 1] : nil
        } ?? "viewin"
      guard ["viewin", "json"].contains(format) else {
        throw SnapshotIssue(message: L10n.text("不支持的格式，请使用 viewin 或 json。"))
      }
      let usb = args.firstIndex(of: "--usb").flatMap {
        $0 + 1 < args.count ? Int(args[$0 + 1]) : nil
      }
      guard !args.contains("--usb") || (usb != nil && args.contains("--port")) else {
        throw SnapshotIssue(message: "Usage: --port PORT --usb DEVICE_ID")
      }
      let targets: [InspectionTarget]
      if let index = args.firstIndex(of: "--port") {
        guard index + 1 < args.count, let port = UInt16(args[index + 1]), port > 0 else {
          throw SnapshotIssue(message: "Usage: --port PORT (1...65535)")
        }
        targets = [try await InspectionClient.target(port: port, usbDeviceID: usb)]
      } else {
        targets = await InspectionClient.discoverDevices()
      }
      if args.contains("--list") {
        for target in targets {
          let suffix = target.usbDeviceID.map { "\t--usb \($0)" } ?? ""
          writeOutput("\(target.port)\t\(target.appName)\t\(target.deviceName)\(suffix)")
        }
        return
      }
      guard let target = targets.first else {
        throw SnapshotIssue(message: L10n.text("没有找到可连接的 ViewinSDK 或 LookinServer 应用。"))
      }
      let destination =
        args.firstIndex(of: "--output").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        ?? "snapshot"
      let capture = try await InspectionClient.capture(target)
      var url = URL(fileURLWithPath: destination)
      if format == "viewin" {
        if url.pathExtension.lowercased() != "viewin" {
          url.appendPathExtension("viewin")
        }
        try SnapshotArchive.write(document: capture.document, images: capture.images, to: url)
      } else {
        try FileManager.default.createDirectory(
          at: url.appendingPathComponent("images"), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(capture.document.snapshot).write(
          to: url.appendingPathComponent("snapshot.json"))
        for (id, data) in capture.images {
          try data.write(to: url.appendingPathComponent("images/\(id).png"))
        }
      }
      writeOutput(
        "Captured \(capture.document.snapshot.nodes.count) nodes, \(capture.images.count) images from \(target.appName) -> \(url.path)"
      )
    } catch {
      FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
      exit(1)
    }
  }

  /// Command results belong on stdout so terminals and agents can consume them.
  private static func writeOutput(_ text: String) {
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
  }
}
