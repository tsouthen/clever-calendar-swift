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
- No third-party dependencies: the ICS parser and recurrence (RRULE) expander are written
  from scratch.

## Requirements

- macOS 26 or later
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

## Layout

- `CleverCalendar/`: the SwiftUI app
- `Packages/CalendarCore/`: ICS, recurrence, CalDAV, storage and timeline layout
- `scripts/`: icon and time-zone table generators, and a CalDAV server probe
- `docs/`: [v1 plan](docs/plan-v1.md) and protocol research

## License

[MIT](LICENSE)
