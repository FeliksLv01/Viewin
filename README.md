<p align="center">
  <a href="https://github.com/FeliksLv01/Viewin">
    <img src=".github/images/viewin-icon.png" width="112" height="112" alt="Viewin icon" />
  </a>
</p>

<h1 align="center">Viewin</h1>

<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><strong>See inside your app’s hierarchy, layout, and properties.</strong></p>
<p align="center">A mobile and macOS UI inspector for developers and AI agents.</p>
<p align="center">AppKit · UIKit · SwiftUI · Android View / XML · Jetpack Compose</p>

<p align="center">
  <a href="https://github.com/FeliksLv01/Viewin/releases">Downloads & Releases</a> ·
  <a href="#getting-started">Getting Started</a> ·
  <a href="#cli-and-agent-skill">CLI / Agent Skill</a> ·
  <a href="https://github.com/FeliksLv01/Viewin/issues">Report an Issue</a>
</p>

<p align="center">
  <img src=".github/images/viewin-overview.png" alt="Viewin: UIKit and SwiftUI hierarchy, 3D preview, and property inspector" width="1200" />
</p>

<p align="center"><sub>A capture of a mixed UIKit and SwiftUI interface, with its hierarchy, 3D preview, and structured inspector.</sub></p>

> Viewin is in early development. Desktop preview builds are available. The capture SDK is [open source](https://github.com/FeliksLv01/ViewinSDK). Android Maven artifacts are available from its public GitHub-hosted repository; SwiftPM can use version `0.2.0`. The sections below distinguish implemented features from capabilities that still need validation.

## Features

- **Explore the actual hierarchy**: a three-column interface with resizable hierarchy and inspector panels, search, focus, and node expansion and collapse.
- **Understand layout relationships**: 2D / 3D previews, free rotation, trackpad zoom, bounds and layer spacing settings, and synchronized selection between the hierarchy and preview.
- **Read structured properties**: geometry, visibility, colors, fonts, shadows, member references, list positions, and framework-specific property groups. Colors support RGBA / HEX.
- **Inspect events and gestures**: read captured recognizers, control events, Target / Action pairs, and semantic actions.
- **Measure distances**: select one layer and hover over another. Supports 2D / 3D, temporary measurement with Option, and a toolbar toggle to keep measurement enabled.
- **Save and share snapshots**: store the hierarchy, properties, and images in a single `.viewin` file, then open it without a device connection.
- **Give agents the same data**: discover apps, capture snapshots, or export JSON and images through the CLI, without opening the desktop app or requiring MCP.

The interface supports English and Simplified Chinese, following macOS system or per-app language preferences. Captured app text, type names, and property API names remain unchanged.

## Supported Frameworks

| Framework | Current capabilities | Limitations |
| --- | --- | --- |
| AppKit / macOS SwiftUI | Visible windows, content view hierarchy, basic control properties and subtree images. SwiftUI logical tree, layout and CALayer textures on macOS 27 | Only uniquely matched text and image leaves use actual layer textures. Other nodes may use composite crops |
| UIKit | View / Layer hierarchy, properties, screenshots, gestures, control events, and Table / Collection item positions | Explicitly enabled in Debug and internal Release builds; some system rendering effects cannot be fully reproduced |
| iOS SwiftUI | Readable logical tree, recognized modifiers and static gestures, and rendering-layer associations | Currently adapted and tested on the iOS 27 simulator; Release capabilities depend on successful runtime reads, with a fallback to the host hierarchy |
| Android View / XML | View tree, layout parameters, resource IDs, state, screenshots, and RecyclerView / AdapterView positions | RecyclerView includes Adapter, LayoutManager, ViewHolder, and binding positions; XML file paths and line numbers are not provided |
| Jetpack Compose | Layout nodes, parameters, modifiers, and semantics in Debug | Internal Release can fall back to semantics; Lazy lists include only placed nodes; independent drawing-layer textures are not available yet |

**A 3D preview does not mean every logical node has its own image.** Only some successfully associated SwiftUI leaf nodes use actual CALayer textures. Other nodes and Compose may only provide a crop of the host’s composited image when a subtree is collapsed. Expanded logical containers show outlines without repeating the entire subtree image.

Snapshots record missing information, partial captures, and unsupported capabilities. SwiftUI private runtime changes, obfuscation, and framework versions may affect capture results.

## Getting Started

### 1. Install the desktop app

Viewin requires **macOS 15.6 or later**. Download the universal ZIP from [GitHub Releases](https://github.com/FeliksLv01/Viewin/releases), unzip it and move Viewin.app to Applications. Preview builds lack Developer ID signing and Apple notarization. macOS may block the first launch.

### 2. Enable the SDK in your app

The desktop app and capture SDK are separate repositories. See [ViewinSDK](https://github.com/FeliksLv01/ViewinSDK) for SwiftPM integration and [Android Maven setup](https://github.com/FeliksLv01/ViewinSDK/blob/main/android/README.md). Android consumers do not need to import SDK source modules.

**iOS**: add the `ViewinSDK` product and start it when your app launches. For SwiftUI inspection, start it before the first SwiftUI host is created.

```swift
import ViewinSDK

try Viewin.start()
// Viewin.stop()
```

The SDK requires iOS 15 or later. Declare the build type with `buildType: .debug` or `.internalRelease`. This is diagnostic information, not a guarantee that a capture capability is available. The host app explicitly decides whether to integrate and enable the SDK in both Debug and internal Release builds.

For **macOS 15+** targets, add [ViewinSDK 0.2.0](https://github.com/FeliksLv01/ViewinSDK/releases/tag/v0.2.0) with SwiftPM and use the same startup call as iOS. Sandboxed apps need **Incoming Connections (Server)**. If an iOS simulator uses the default port, use `try Viewin.start(port: 48726)`. Automatic discovery checks `48721...48726`.

**Android**: after adding the [SDK Maven repository](https://github.com/FeliksLv01/ViewinSDK/blob/main/android/README.md), depend on `io.github.felikslv01.viewin:viewin-sdk:0.1.0` or `io.github.felikslv01.viewin:viewin-compose:0.1.0`. Start the SDK in `Application.onCreate`. View-based apps depend on `viewin-sdk`. Compose apps use the optional `viewin-compose` module, which includes the base SDK, and start it before the first `setContent` call.

```kotlin
Viewin.start(
    this,
    buildType = if (BuildConfig.DEBUG) Viewin.BuildType.DEBUG
                else Viewin.BuildType.INTERNAL_RELEASE
)
// Viewin.stop()
```

Android API 29 or later is required. The current Compose integration targets UI / tooling-data 1.10.6; other versions need further validation.

### 3. Connect and inspect

**iOS apps with LookinServer** can connect without adding ViewinSDK. Disconnect the Lookin client and keep the app in the foreground. The read-only adapter supports LookinServer protocol v7, including UIKit / CALayer hierarchy, frames, visibility, basic properties, layer images and saving as `.viewin`. It does not import Lookin files, edit properties, reproduce all attribute groups or extract the SwiftUI logical tree.

The desktop app and CLI launch the bundled `viewin-lookin-bridge` on demand and receive snapshots and images over pipes. No separate service or extra listening port is required.

Discovery checks simulator ports `47164–47169` and USB ports `47175–47179` via usbmuxd. Run `viewin --list` and use the reported port and USB device ID for a physical device, e.g. `viewin --port 47175 --usb 3`.

Keep mobile apps in the foreground or leave a Mac app window visible and unminimized, then open Viewin. The start screen shows discovered apps. A single app is captured automatically; with multiple apps, click a preview to enter. Switch apps from the toolbar or open a saved snapshot at any time.

| Connection | Current status |
| --- | --- |
| Local macOS app | Verified over the local SDK connection, including inactive apps |
| iOS simulator | Verified; direct local connection to the SDK |
| Android emulator | Verified; automatic discovery and ADB forwarding |
| Android device over USB | Implemented; requires USB debugging authorization; physical-device testing is pending |
| iOS device over USB | LookinServer path implemented, pending device verification. ViewinSDK is unsupported |
| Wireless discovery and pairing | Planned |

By default, the SDK listens only on `127.0.0.1:48721`. For Android, start the local ADB server through Android Studio or `adb start-server` first. Viewin communicates directly with the ADB server to discover devices and establish forwarding on demand, without launching an external ADB process.

If your app does not appear, confirm that the SDK is running, the app has a visible window or is in the foreground, and Android’s ADB server and device authorization are ready, then refresh discovery.

## CLI and Agent Skill

The desktop app includes a CLI. Open **Settings → Agent** to install or update the `viewin` skill and copy CLI commands. With the skill installed, agents can inspect apps without opening Viewin.

- The default directory is `~/.agents/skills/viewin`. You can also choose the Codex, Claude Code, OpenCode, or Pi directory, or a custom location.
- The first installation uses the system folder picker to authorize access. A security-scoped bookmark is saved for later updates.
- Installation does not change agent MCP or permission settings, or overwrite a same-name skill from another source.
- The launcher uses the full path to the bundled CLI. No Swift / Xcode installation or PATH configuration is required.
- After moving the desktop app, update the skill in Settings. If an agent does not discover it, start a new session or restart the agent.

These examples assume Viewin is installed at `/Applications/Viewin.app`:

```sh
# List available apps, including ports, app names, and devices
"/Applications/Viewin.app/Contents/Helpers/viewin" --list

# Capture a specific target into a single snapshot file
"/Applications/Viewin.app/Contents/Helpers/viewin" \
  --port 48721 --output capture.viewin

# Export snapshot.json and an images/ directory for agent analysis
"/Applications/Viewin.app/Contents/Helpers/viewin" \
  --port 48721 --format json --output capture-data
```

Android targets in `--list` may use automatically assigned local ADB forwarding ports; use the actual port shown. Without `--port`, capture uses the first discovered target. Specify a port when multiple apps are available.

The CLI currently supports discovery and capture. It does not tap controls, execute gestures, or modify runtime properties.

## Snapshot Format

A `.viewin` file is a ZIP archive containing:

```text
capture.viewin
├── manifest.json        # Format version and image path mappings
├── snapshot.json        # Hierarchy, geometry, properties, capabilities, and capture status
└── images/              # Images deduplicated by content
```

JSON is compressed; PNG images are stored without additional compression and deduplicated by content. The CLI’s JSON export mode writes a directly readable directory. The desktop app can also read older `.inview` / `.uiinspector` snapshots.

## App Updates

Download preview updates manually from [GitHub Releases](https://github.com/FeliksLv01/Viewin/releases). The v0.3.0 package disables [Sparkle](https://sparkle-project.org/) updates and ships without an `appcast.xml` feed.

## References and Dependencies

Interaction and capture approaches draw inspiration from [Lookin](https://github.com/QMUI/Lookin), [LookInside](https://github.com/LookInsideApp/LookInside), and [CodeLocator](https://github.com/bytedance/CodeLocator). Viewin uses an independent SDK and protocol and does not embed these projects’ runtime code.

Desktop dependencies are [Sparkle](https://github.com/sparkle-project/Sparkle) and [ZIPFoundation](https://github.com/weichsel/ZIPFoundation).
