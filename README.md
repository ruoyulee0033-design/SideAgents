<p align="center"><img src="Resources/SideAgents.png" alt="SideAgents app icon" width="112"></p>
<h1 align="center">SideAgents</h1>

SideAgents is a macOS sidebar for switching between desktop apps. It shows running apps, notification badges and service reachability. For Codex and Antigravity, it can also display remaining quotas and flag requests that need a response.

## Build and run

Use macOS 15 or later and Xcode with a Swift 6 toolchain. The app uses AppKit, system frameworks and SQLite. It has no external package dependencies.

```sh
git clone https://github.com/ruoyulee0033-design/SideAgents.git
cd SideAgents
./Scripts/check.sh
open dist/SideAgents.app
```

The script runs the tests, builds a release binary for your Mac, generates the icon set and verifies the signed app. To build without running the tests, use `./Scripts/build-app.sh`. The default build uses an ad hoc signature and has not been notarized.

For daily use, quit the test copy, move `SideAgents.app` to your Applications folder and open it there. Right-click a sidebar icon to turn on **Open at Login**. Keep just one copy running.

## Language

The interface defaults to Simplified Chinese on first launch. Right-click any sidebar icon and open the globe submenu directly below the display selector. Choose **English** or **Simplified Chinese**. Changes take effect immediately and persist across launches. macOS controls system dialogs and display names.

## Controls

| Action | Result |
| --- | --- |
| Click an icon | Launch the app or switch to it. |
| Click the active app again | Minimize the focused window when Accessibility access is available. Otherwise, hide the app. |
| Drag an icon | Change its position in the sidebar. |
| Right-click | Add or remove apps, choose a display or language, recheck connections or change login settings. |
| Hover over an icon | Read its status and available quota details. |
| Hold a local file over a supported app | Switch to the app and continue dragging into the chat. |
| Drop a file on a supported icon | Keep it on the file shelf for 60 seconds. Drag the card into the intended chat to attach it. |

SideAgents runs without its own Dock icon. Adding an app to the sidebar leaves that app’s Dock behavior unchanged.

## Status indicators

A white dot marks a running app. A blue line marks the active app. A red mark indicates a connection problem. The upper-right badge reflects the app’s existing notification label. A brief bounce signals a newly detected request for input.

| Feature | ChatGPT / Codex | Antigravity | Gemini | Other apps |
| --- | --- | --- | --- | --- |
| Switch apps and mirror available badges | Yes | Yes | Yes | Yes |
| Connection check | ChatGPT | Cloud Code | Gemini | Shared internet check |
| Request detection | Desktop logs | Local summaries | — | — |
| Quota display | One bar | Two bars | — | — |
| File shelf | Yes | Yes | Yes | — |

The ChatGPT entry targets the Codex desktop app. In Antigravity, the top bar represents Gemini and the bottom bar represents third-party models. Bar height shows the percentage remaining in the five-hour window, falling back to the weekly balance. Color reflects the weekly balance.

| Weekly quota remaining | Color |
| --- | --- |
| 50% or more | Green |
| 20% to 49% | Yellow |
| Below 20% | Red |
| Only a five-hour reading is available | Gray |

Quota readings depend on recent local Cockpit Tools records. Launching and switching work without these records. Request detection depends on internal app formats and may miss events. A reachable service can still reject a model request.

## Upgrading an existing installation

To retain preferences from an earlier build, pass its bundle identifier to the build script. Adjust the path to match the installed app before replacing it.

```sh
installed="$HOME/Applications/SideAgents.app"
id=$(plutil -extract CFBundleIdentifier raw "$installed/Contents/Info.plist") &&
  BUNDLE_ID="$id" ./Scripts/build-app.sh
```

Quit the previous instance before replacing it. Check **Open at Login** and any Accessibility permissions after launching the new build.

## Documentation

- [Architecture, network requests and local data access](docs/architecture.md)
- [Design decisions and limitations](docs/positioning.md)
- [Development and testing](CONTRIBUTING.md)
- [Release history](CHANGELOG.md)

## License

[MIT License](LICENSE)
