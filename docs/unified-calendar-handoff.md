# Project Handoff: Unified Calendar Availability Viewer (Kopano + Google)

## 1. Project Goal & Core Requirements
Build a personal, unified read-only (and optionally read-write) calendar availability viewer that displays a single chronological daily/weekly schedule across two sources—**Google Calendar** and a **self-hosted Kopano server**—so open appointment slots can be identified at a glance.

* **Primary Motivation:** Bypass Apple's built-in macOS Calendar / `EventKit` / `dataaccessd` sync daemon, which stalls or fails authentication on internet accounts and Kopano's `kopano-ical` gateway.
* **Key Functional Requirements:**
  * View merged busy/free blocks across Google Calendar and Kopano simultaneously.
  * Frequent background updates (every 1–3 minutes) without wasting bandwidth or re-downloading full calendar histories.
  * Fast startup and offline resilience via local caching.
  * Two viable implementation architectures explored: **Architecture A (Chrome Extension - Manifest V3)** and **Architecture B (Multiplatform SwiftUI App for macOS + iOS with WidgetKit)**.

---

## 2. Architecture A: Chrome Extension (Manifest V3) — *Current Leading Option*
Ideal if checking availability primarily while working in Chrome on macOS and wanting to piggyback on active browser sessions without storing passwords.

### A. Authentication & Data Fetching
1. **Kopano (Active Browser Session via `kopano.php`):**
   * Reuses the active `KOPANO_WEBAPP` session cookie and CSRF/session token when logged into Kopano WebApp (`https://<kopano-host>/webapp/`).
   * Uses `host_permissions` for `https://<kopano-host>/*` and `fetch(..., { credentials: "include" })` against Kopano WebApp's internal JSON/PHP endpoint (`kopano.php`) rather than the CalDAV port (which requires HTTP Basic Auth).
   * **Caveat:** Requires an active Kopano WebApp login session in Chrome; loses access if the WebApp session expires.
2. **Google Calendar (`chrome.identity` + Calendar REST API v3):**
   * Uses `chrome.identity.getAuthToken({ interactive: false })` to silently obtain a `Bearer` token from the active Chrome Google profile (after a one-time `interactive: true` consent prompt).
   * Queries `https://www.googleapis.com/calendar/v3/calendars/primary/events` with:
     * `singleEvents=true` (server-side `RRULE` recurrence expansion).
     * `timeMin` / `timeMax` (e.g., today through +7 or +14 days).
     * `fields=items(id,summary,start,end,status),nextSyncToken` (reduces payload ~80%).
     * `syncToken` on subsequent polls for incremental delta updates (<1 KB).
   * **Fallback for Non-Chrome Browsers (Arc, Brave, Edge):** If `chrome.identity.getAuthToken` is unavailable, fall back to Google's private `.ics` feed URL stored in `chrome.storage.local` with `If-None-Match` (`ETag`) conditional `GET` requests.

### B. Extension Structure & Caching
* **Files:** `manifest.json` (MV3), `background.js` (service worker using `chrome.alarms` for 2-minute polling + `chrome.storage.local` caching), `popup.html` / `popup.js` (merged daily timeline & free-slot calculator).
* **Permissions:** `["identity", "storage", "alarms"]` + `host_permissions` for Kopano host and `https://www.googleapis.com/*`.

---

## 3. Architecture B: Native SwiftUI App (macOS Menu Bar + iOS + Widgets)
Ideal if needing always-on menu bar access independent of Chrome, iOS companion support, Home Screen/Desktop widgets, and documented standard protocols that never suffer browser session timeouts.

### A. Authentication & Data Fetching
1. **Kopano CalDAV (`URLSession` + macOS/iCloud Keychain):**
   * Connects directly over HTTPS using HTTP Basic Auth (credentials stored in Keychain with `kSecAttrSynchronizable` for Mac/iPhone sync).
   * Endpoint: `https://<kopano-host>/caldav/<username>/<Calendar>/` (or `/ical/<username>/<Calendar>/` for flat read-only `.ics`).
   * **Kopano-Specific Quirks to Handle:**
     * **Skip `PROPFIND` capability checks:** `kopano-ical` omits `VEVENT` from `supported-calendar-component-set`, causing strict clients to ignore the calendar.
     * **Do not use `<C:expand>`:** Expand `RRULE`s locally in Swift (`RRuleKit` or `RRuleSwift`) rather than relying on server-side expansion.
   * **Bandwidth-Efficient 2-Step Sync:**
     1. Send `PROPFIND` (`Depth: 1`) requesting only `<D:getetag/>` within a 7–14 day `<C:time-range>`.
     2. Compare returned `ETag`s against cached `ETag`s; fetch `<C:calendar-data/>` via `calendar-multiget` `REPORT` **only** for changed `href`s.
2. **Google Calendar (Private `.ics` Feed + `If-None-Match`):**
   * Zero external SDKs or OAuth setup required.
   * Fetch Google's secret `.ics` URL via `URLSession` sending the saved `ETag` in `If-None-Match` (returns `304 Not Modified` when unchanged).
   * **Fast Local Filtering:** On `200 OK`, scan `.ics` lines sequentially; if a `VEVENT` has no `RRULE` and falls outside the 7–14 day window, discard immediately (<5 ms for multi-year feeds).

### B. Multiplatform & WidgetKit Architecture
* **Shared Core (`CalendarCore`):** Networking, `.ics` + `RRULE` parser, availability gap calculator, and `Codable` JSON cache (`cache.json`).
* **App Groups & Keychain Sharing:** Store `cache.json` in a shared App Group container (`group.com.<user>.availability`) so macOS `MenuBarExtra`, iOS app, and `WidgetKit` extensions read/update the same cache.
* **Midnight Rollover Rule:** Cache raw `RRULE` strings for recurring events (or trigger a local re-expansion at midnight) so new days entering the rolling window populate even if Google returns `304 Not Modified`.
* **Read/Write Upgrade Path:** CalDAV natively supports creating (`PUT` with `If-None-Match: *`), editing (`PUT` with `If-Match: <etag>`), and deleting (`DELETE`) events on Kopano. Google also offers a CalDAV endpoint (`https://apidata.googleusercontent.com/caldav/v2/<calendar-id>/events`), though it requires OAuth 2.0 `Bearer` tokens.

---

## 4. Reference Code Snippets

### Chrome Extension `manifest.json` (Manifest V3)
```json
{
  "manifest_version": 3,
  "name": "Unified Availability",
  "version": "1.0.0",
  "permissions": ["identity", "storage", "alarms"],
  "host_permissions": [
    "https://your-kopano-server/*",
    "https://www.googleapis.com/*"
  ],
  "background": {
    "service_worker": "background.js"
  },
  "action": {
    "default_popup": "popup.html"
  },
  "oauth2": {
    "client_id": "YOUR_CHROME_EXTENSION_CLIENT_ID.apps.googleusercontent.com",
    "scopes": [
      "https://www.googleapis.com/auth/calendar.readonly"
    ]
  }
}
```

### Chrome Extension Google Fetcher (`background.js`)
```javascript
async function fetchGoogleEvents(timeMinISO, timeMaxISO) {
  const { token } = await chrome.identity.getAuthToken({ interactive: false });

  const url = new URL("https://www.googleapis.com/calendar/v3/calendars/primary/events");
  url.searchParams.set("singleEvents", "true");
  url.searchParams.set("timeMin", timeMinISO);
  url.searchParams.set("timeMax", timeMaxISO);
  url.searchParams.set("fields", "items(id,summary,start,end,status),nextSyncToken");

  const res = await fetch(url, {
    headers: { Authorization: `Bearer ${token}` }
  });

  if (res.status === 401) {
    await chrome.identity.removeCachedAuthToken({ token });
    return fetchGoogleEvents(timeMinISO, timeMaxISO);
  }

  return res.json();
}
```

### Kopano CalDAV `curl` Verification Command
```bash
curl -i -u "your_username:your_password" \
  -X REPORT "https://your-server/caldav/your_username/Calendar/" \
  -H "Depth: 1" \
  -H "Content-Type: application/xml; charset=utf-8" \
  --data '<?xml version="1.0" encoding="utf-8" ?>
<C:calendar-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">
  <D:prop><C:calendar-data/></D:prop>
  <C:filter>
    <C:comp-filter name="VCALENDAR">
      <C:comp-filter name="VEVENT">
        <C:time-range start="20261210T000000Z" end="20261217T000000Z"/>
      </C:comp-filter>
    </C:comp-filter>
  </C:filter>
</C:calendar-query>'
```

---

## 5. Immediate Next Steps for Implementation
1. **Confirm Target Platform:** Decide whether to build the **Chrome Extension** first (fastest route using existing browser sessions) or the **SwiftUI Menu Bar / iOS App** (best for standalone reliability and widgets).
2. **If Building the Chrome Extension:**
   * Open Chrome DevTools (`Network` tab) while loading Kopano WebApp to capture the exact JSON request payload/headers sent to `kopano.php` for calendar listing.
   * Create a Google Cloud Console OAuth Client ID (Application type: *Chrome Extension*) and add it to `manifest.json` (or configure the private `.ics` URL fallback).
   * Implement the `popup.html` / `popup.js` unified timeline view and free-slot gap calculator.
3. **If Building the SwiftUI App:**
   * Verify the Kopano CalDAV URL via the `curl` test above.
   * Scaffold a Multiplatform Xcode project with an App Group and implement `CalendarCore` (`PROPFIND` + `multiget` for Kopano, `If-None-Match` `.ics` parser for Google, and `cache.json`).
