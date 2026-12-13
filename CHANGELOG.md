# Changelog

## 2.6.0 · 2026-12-13

- Renamed AgentBar to SideAgents across the macOS app, Swift package, test target and build scripts.
- Replaced the app icon with a joined S and A monogram and a status dot.
- Added a language menu for Simplified Chinese and English. The initial selection is Simplified Chinese. SideAgents remembers the selection across launches.
- Updated the repository documentation in English.
- Changed the default bundle identifier to `local.sideagents.desktop`. Existing installations can retain their identifier with the `BUNDLE_ID` build option.

## 2.5.0 · 2026-12-13

- Renamed LeftBar to AgentBar.
- Split the source into a Swift package with launcher, UI and monitoring components.
- Added tests, packaging scripts, an optional macOS CI example and data access notes.

## 2.4

- Combined file change notifications with periodic checks and cached quota readings.
- Reduced external badge queries and unnecessary redraws.
- Paused background checks during display sleep and resumed them on wake.
