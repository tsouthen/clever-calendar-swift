# Clever Calendar

A native, read-only calendar app for macOS, built with SwiftUI. It combines calendars from
several sources into one view and works in any time zone.

## Features

- **Subscribed calendars** from any iCal (`.ics`) URL: Google's secret address, Outlook /
  Microsoft 365 published calendars, iCloud public calendars. `webcal://` links work too.
- **CalDAV** with HTTP Basic Auth, tested against Kopano.
- Agenda, day, week, work-week and month views.
- Sidebar with a month grid and a calendar list (visibility, rename, color).
- Automatic refresh and offline status.
- Passwords and subscription URLs are stored in the macOS Keychain.
- Updates itself from GitHub releases using [Sparkle](https://sparkle-project.org). It's the
  only third-party dependency: the ICS parser and recurrence (RRULE) expander are written
  from scratch.

## Requirements

- macOS 15 (Sequoia) or later, Apple Silicon or Intel (universal build)
- Xcode 26 to build
- Xcode with Swift 6.2
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

The Xcode project is generated from `project.yml` and isn't committed.

```bash
xcodegen generate
open CleverCalendar.xcodeproj
```

`project.yml` sets a specific `DEVELOPMENT_TEAM` and manual code signing. Change it to your
own team (or switch to automatic signing) before building.

## Tests

The core logic lives in the `CalendarCore` Swift package and has no UI dependencies:

```bash
cd Packages/CalendarCore
swift test
```

## Releasing

`scripts/release.sh <version>` builds a signed DMG, writes a Sparkle appcast and publishes
both as a GitHub release (tagged `v<version>` from `main`). Installed copies find the
appcast at `releases/latest/download/appcast.xml` and offer the update.

```bash
scripts/release.sh 0.2.0 --no-publish   # build into build/release/ and check it first
scripts/release.sh 0.2.0                # tag, upload and publish
```

The working tree must be clean and pushed. One-time setup:

- **Update-signing key.** Sparkle verifies updates with an EdDSA key. The private key lives in
  your login keychain under the account `clevercalendar`; the public half is `SUPublicEDKey`
  in `project.yml`. Back it up (`generate_keys --account clevercalendar -x key.txt`, from
  Sparkle's `bin/`): if it's lost, installed copies can never update again. To set up on a new
  Mac, import it with `generate_keys --account clevercalendar -f key.txt`.
- **Notarization (recommended).** Without it, other people's Macs block the first launch
  (right-click > Open). It needs a paid Apple Developer account and a *Developer ID
  Application* certificate. Store notary credentials once with
  `xcrun notarytool store-credentials <profile>`, then:

  ```bash
  DEVELOPER_ID_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  NOTARY_PROFILE=<profile> scripts/release.sh 0.2.0
  ```

  To avoid typing those each time, copy `scripts/release.env.example` to
  `scripts/release.local.env` (gitignored) and fill it in; the script reads it automatically.

## Layout

- `CleverCalendar/`: the SwiftUI app
- `Packages/CalendarCore/`: ICS, recurrence, CalDAV, storage and timeline layout
- `scripts/`: release script, icon and time-zone table generators, and a CalDAV server probe
- `docs/`: [v1 plan](docs/plan-v1.md) and protocol research

## License

[MIT](LICENSE)
