# Architecture and privacy

## Project layout

| Location | Responsibility |
| --- | --- |
| Package.swift | SwiftPM executable and XCTest targets |
| Sources/SideAgents/SideAgentsApp.swift | AppKit entry point and application lifetime |
| Sources/SideAgents/Launcher.swift | Floating panel, menus, window switching, display preferences, login items and update scheduling |
| Sources/SideAgents/LaunchTarget.swift | Bundle identifiers and application path resolution |
| Sources/SideAgents/Language.swift and Translations.json | Language selection and bilingual interface text |
| Sources/SideAgents/UI | Drag and drop, file shelf and badge drawing |
| Sources/SideAgents/Monitoring | Quotas, request detection, file events, reachability and badge retrieval |
| Tests/SideAgentsTests | Synthetic test cases |
| Resources and Tools | Bundle metadata, preview icon and Swift icon generator |
| Scripts and docs/examples | Build and verification scripts, plus an optional CI template |

## Scheduling

The main thread owns the panel and its controls. A serial utility queue reads local state. File events trigger coalesced updates. A two-second timer also checks metadata to catch log rotation and atomic replacement. Every other tick refreshes notification badges. Display sleep pauses polling, file watchers and scheduled network checks. Wake triggers a refresh.

## Data access

- **Requests.** The Codex adapter reads recent desktop log entries for the running process and matches permission or question notifications. The Antigravity adapter reads recent rows from the local conversation summaries database and checks waiting-step fields. It deduplicates requests by conversation and step. A bounce calls attention to a request. Handling it requires returning to the app.
- **Quotas.** The app reads account identifiers and quota samples from Cockpit Tools SQLite databases in the user's home directory. It opens those databases in read-only mode. Database and WAL changes invalidate cached values. New calculations ignore samples older than an hour. Users do not need to enter API keys.
- **Badges.** The app dynamically resolves private LaunchServices symbols to read existing status labels. If those calls are unavailable or fail, it tries the system lsappinfo utility. Accessibility access can supply additional labels from the Dock. macOS updates may affect these mechanisms.
- **Windows and files.** The language preference, app list, app paths and chosen display are stored in local UserDefaults. Accessibility access enables focused-window minimization. Without it, SideAgents can hide the application. The file shelf holds local file URLs temporarily. The user attaches files to the intended conversation by dragging them from the card.

## Network traffic

SideAgents issues HTTPS HEAD requests for categories of apps currently running. Codex uses chatgpt.com, Gemini uses gemini.google.com and Antigravity uses daily-cloudcode-pa.googleapis.com. Other apps share a check against captive.apple.com with www.apple.com.cn as a fallback.

Successful checks repeat after about 60 seconds. The first failure triggers a second check after three seconds. Two failures mark the target unavailable, with retries every ten seconds. Network path changes also trigger checks. Some HTTP 4xx responses count as reachable because the probe runs without authentication.

These requests do not include chat content, attached files, quota data, account identifiers or login credentials. The destination servers can observe ordinary connection metadata. The local logs and databases may contain sensitive information. Do not include them in bug reports or test fixtures.
