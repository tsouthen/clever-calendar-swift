# Clever Calendar — v1 Plan

Background and protocol research: [unified-calendar-handoff.md](unified-calendar-handoff.md)
(Architecture B, the native SwiftUI app, is the one we are building).

## v1 scope

- macOS only for now (minimum macOS 26). iOS, menu bar extra and widgets come later.
- Read-only. No editing, no notifications.
- Calendars, any number of each:
  - **Google** via the secret iCal (`.ics`) URL, fetched with `If-None-Match` / ETag.
  - **CalDAV**, primarily Kopano (`kopano-ical`), with HTTP Basic Auth.
- Sidebar: date picker + flat list of calendars (no grouping). Per calendar: visibility
  toggle, rename, color.
- Views: agenda, day, week, work week (Mon–Fri), month.

## Decisions

- **Bundle ID:** `com.listotechnologies.clevercalendar`.
- **Project:** XcodeGen (`project.yml`); the `.xcodeproj` is generated and not committed.
- **Shared code** lives in the local Swift package `Packages/CalendarCore` (no UI), so the
  iOS app, menu bar extra and widgets can reuse it.
- **No third-party dependencies.** We write our own ICS parser and recurrence (RRULE)
  expander. Surveyed libraries either don't expand recurrences or are immature.
- **Time zones:** assume all events are in local time.
  - UTC times (`...Z`) are converted to local time.
  - Standard IANA `TZID`s are honoured via Foundation.
  - Unknown `TZID`s (e.g. Windows names from Kopano) and floating times are read as local.
  - No `VTIMEZONE` parsing.
- **Recurrence** is expanded in local wall-clock time (a 9:00 meeting stays at 9:00 across
  DST changes).
- **Sync window:** about 1 month back to 12 months ahead, widened when navigating past it.
- **Storage:** calendar settings in JSON and per-calendar event caches in Application
  Support (moving to an App Group container when widgets arrive). Secrets (CalDAV password,
  Google secret URL) in Keychain.
- **Kopano:** auto-detected from server headers / `PRODID` (signals to be confirmed against
  the real server), with a manual "Kopano" checkbox. Quirks:
  - ignore `supported-calendar-component-set`
  - never use `<C:expand>`; expand recurrences locally
- **Week start** follows the system locale; work week is the Mon–Fri inside that week.

## Milestones

| #  | Milestone | Suggested model / effort |
|----|-----------|--------------------------|
| M0 | Scaffold: git, `project.yml`, app target + `CalendarCore` package, window with sidebar layout | Opus, Medium |
| M1 | Core: ICS parser, RRULE expansion, time handling, event model, tests | Opus, **High** |
| M2 | Google `.ics` calendars: add sheet, Keychain, saved settings, sidebar list (visibility, rename, color), simple agenda | Opus, Medium |
| M3 | CalDAV + Kopano: discovery, calendar picker, ETag sync, Kopano detection and quirks | Opus, **High** |
| M4 | Views: day / week / work-week time grid, month grid, agenda; date picker linked; ⌘1–5, ⌘T | Opus, Medium |
| M5 | Refresh and polish: periodic + on-wake + manual refresh, per-calendar error status, event detail popover | Sonnet, Medium |

## Open items

- Kopano test access for M3 (likely: user runs supplied `curl` commands, responses saved as
  sanitized fixtures).
- Keychain on macOS works best with a real signing team; may need the Apple Developer team ID
  at M2.
