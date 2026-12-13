# Developing SideAgents

Use a feature branch and describe the behavior you changed. Include the macOS and Xcode versions used for testing. Use synthetic fixtures for logs and databases, including stale data, missing fields and invalid values.

## Local checks

Run these commands from the repository root.

```sh
swift format format --in-place --recursive Sources Tests Tools
./Scripts/check.sh
git diff --check
```

Run `swift test` for unit tests alone. Set `SIGN_IDENTITY` to an existing signing identity if needed. Keep signing credentials, real app data, personal paths and screenshots containing private information out of commits. Build output belongs in `.build/` and `dist/`.

The [GitHub Actions example](docs/examples/macos-ci.yml) is inactive. Maintainers can copy it to `.github/workflows/ci.yml` to run the checks manually or on pull requests to main.

## Icon changes

Edit `Tools/Icon.swift` and refresh the README preview. Check the small sizes as well as the full-size artwork. The build script generates the ICNS file from this same source.

```sh
swift Tools/Icon.swift .build/SideAgents.iconset
cp .build/SideAgents.iconset/icon_128x128@2x.png Resources/SideAgents.png
```

## Interface text

Keep repository documentation and code comments in English. Add user-facing text to `Sources/SideAgents/Translations.json` under both language codes, and register its key in `Language.swift`. The tests check coverage and placeholder counts.

## Desktop regression checks

1. Verify the first launch uses Simplified Chinese. Switch to English, relaunch, and switch back. Verify the icon, menus, tooltips and accessibility labels.
2. Check switching, minimizing and hiding with and without Accessibility permission.
3. Reorder apps, choose another display and relaunch. Verify the order and display selection.
4. Check quota bars with fresh, partial and missing samples. Test connection loss and recovery.
5. Confirm a newly detected request triggers a bounce and a duplicate event does not.
6. Drag a harmless local file across an icon and test shelf expiry. Verify that no message is sent automatically.
7. Sleep and wake the displays. Check that monitoring resumes once and the login item points to the intended installation.
