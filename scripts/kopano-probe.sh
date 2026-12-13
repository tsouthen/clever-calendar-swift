#!/bin/bash
# Probes a CalDAV server (Kopano) and saves the raw responses, so Clever Calendar's CalDAV
# support can be built and tested against what the server really sends.
#
# Usage:   scripts/kopano-probe.sh <caldav-url> <username> [calendar-href]
# Example: scripts/kopano-probe.sh https://mail.example.com/caldav/ todd
#
# - Prompts for the password (not echoed, not saved; passed to curl via a temporary
#   config file that is deleted on exit).
# - Read-only: PROPFIND, REPORT and OPTIONS requests only.
# - Output goes to Secrets/kopano-probe/ (git-ignored). It contains your calendar data.

set -u
BASE="${1:?usage: $0 <caldav-url> <username> [calendar-href]}"
KUSER="${2:?usage: $0 <caldav-url> <username> [calendar-href]}"
CHOSEN="${3:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Secrets/kopano-probe"
mkdir -p "$OUT" && chmod 700 "$OUT"

read -r -s -p "Password for $KUSER: " KPASS; echo
CFG="$(mktemp)"; chmod 600 "$CFG"; trap 'rm -f "$CFG"' EXIT
# curl config: user = "name:password", with \ and " escaped.
KUSER="$KUSER" KPASS="$KPASS" python3 -I -c '
import os
v = (os.environ["KUSER"] + ":" + os.environ["KPASS"]).replace("\\", "\\\\").replace("\"", "\\\"")
print("user = \"" + v + "\"")' > "$CFG"
unset KPASS

# --- helpers ---------------------------------------------------------------

req() { # name method url depth [body]
  local name=$1 method=$2 url=$3 depth=$4 body=${5:-}
  local args=(-sS -K "$CFG" -X "$method" -D "$OUT/$name.headers" -o "$OUT/$name.xml"
              -w '%{http_code}' -H "Content-Type: application/xml; charset=utf-8")
  [ -n "$depth" ] && args+=(-H "Depth: $depth")
  [ -n "$body" ] && args+=(--data-binary "$body")
  local code
  code=$(curl "${args[@]}" "$url") || { echo "  $name: curl failed (see message above)"; return 1; }
  echo "$method $url (Depth: ${depth:--})" > "$OUT/$name.request"
  echo "  $name: HTTP $code"
}

# Prints the first <href> inside the first element named $2 (any namespace), made absolute.
prop_href() {
  python3 -I - "$1" "$2" "$BASE" <<'PY'
import sys, urllib.parse, xml.etree.ElementTree as ET
path, name, base = sys.argv[1:]
try:
    root = ET.parse(path).getroot()
except Exception:
    sys.exit(0)
for el in root.iter():
    if el.tag.split('}')[-1] == name:
        for h in el.iter():
            if h.tag.split('}')[-1] == 'href' and (h.text or '').strip():
                print(urllib.parse.urljoin(base, h.text.strip())); sys.exit(0)
PY
}

# Lists collections whose resourcetype includes <calendar/>: "absolute-url<TAB>displayname".
calendars() {
  python3 -I - "$1" "$BASE" <<'PY'
import sys, urllib.parse, xml.etree.ElementTree as ET
path, base = sys.argv[1:]
local = lambda el: el.tag.split('}')[-1]
try:
    root = ET.parse(path).getroot()
except Exception:
    sys.exit(0)
for resp in root:
    if local(resp) != 'response':
        continue
    href = next((e.text.strip() for e in resp if local(e) == 'href' and e.text), None)
    types = [local(e) for rt in resp.iter() if local(rt) == 'resourcetype' for e in rt]
    names = [e.text or '' for e in resp.iter() if local(e) == 'displayname']
    if href and 'calendar' in types:
        print(urllib.parse.urljoin(base, href) + '\t' + (names[0] if names else ''))
PY
}

# Lists the first $2 <href>s of <response> elements (absolute).
response_hrefs() {
  python3 -I - "$1" "$2" "$BASE" <<'PY'
import sys, urllib.parse, xml.etree.ElementTree as ET
path, limit, base = sys.argv[1], int(sys.argv[2]), sys.argv[3]
local = lambda el: el.tag.split('}')[-1]
try:
    root = ET.parse(path).getroot()
except Exception:
    sys.exit(0)
n = 0
for resp in root:
    if local(resp) == 'response' and n < limit:
        href = next((e.text.strip() for e in resp if local(e) == 'href' and e.text), None)
        if href:
            print(href); n += 1
PY
}

RANGE_START=$(python3 -I -c 'import datetime as d; print((d.datetime.now(d.timezone.utc)-d.timedelta(days=30)).strftime("%Y%m%dT000000Z"))')
RANGE_END=$(python3 -I -c 'import datetime as d; print((d.datetime.now(d.timezone.utc)+d.timedelta(days=60)).strftime("%Y%m%dT000000Z"))')

# --- probe -----------------------------------------------------------------

echo "Saving responses to $OUT"

echo "1. Server capabilities"
req 01-options OPTIONS "$BASE" ""

echo "2. Who am I (principal)"
req 02-base-propfind PROPFIND "$BASE" 0 '<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/><d:principal-URL/><d:resourcetype/><d:displayname/></d:prop></d:propfind>'
PRINCIPAL=$(prop_href "$OUT/02-base-propfind.xml" current-user-principal)
[ -z "$PRINCIPAL" ] && PRINCIPAL=$(prop_href "$OUT/02-base-propfind.xml" principal-URL)
[ -z "$PRINCIPAL" ] && PRINCIPAL="$BASE"
echo "   principal: $PRINCIPAL"

echo "3. Calendar home"
req 03-principal-propfind PROPFIND "$PRINCIPAL" 0 '<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><c:calendar-home-set/><d:displayname/><c:calendar-user-address-set/></d:prop></d:propfind>'
HOME_URL=$(prop_href "$OUT/03-principal-propfind.xml" calendar-home-set)
[ -z "$HOME_URL" ] && HOME_URL="$PRINCIPAL"
echo "   calendar home: $HOME_URL"

echo "4. Calendars"
req 04-home-propfind PROPFIND "$HOME_URL" 1 '<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:cs="http://calendarserver.org/ns/" xmlns:ical="http://apple.com/ns/ical/">
<d:prop><d:resourcetype/><d:displayname/><ical:calendar-color/><ical:calendar-order/><cs:getctag/><d:sync-token/><d:getetag/>
<c:supported-calendar-component-set/><c:calendar-description/><c:calendar-timezone/><d:current-user-privilege-set/></d:prop></d:propfind>'
calendars "$OUT/04-home-propfind.xml" | tee "$OUT/calendars.txt" | sed 's/^/   /'

CAL="$CHOSEN"
[ -z "$CAL" ] && CAL=$(head -1 "$OUT/calendars.txt" | cut -f1)
if [ -z "$CAL" ]; then
  echo "No calendar collections found; stopping. The saved files still help."
  exit 0
fi
echo "   probing calendar: $CAL"

echo "5. Calendar properties"
req 05-calendar-propfind PROPFIND "$CAL" 0 '<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:" xmlns:cs="http://calendarserver.org/ns/"><d:prop><cs:getctag/><d:sync-token/><d:displayname/></d:prop></d:propfind>'

echo "6. Event ETags in a time range ($RANGE_START .. $RANGE_END)"
req 06-query-etags REPORT "$CAL" 1 "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<c:calendar-query xmlns:d=\"DAV:\" xmlns:c=\"urn:ietf:params:xml:ns:caldav\"><d:prop><d:getetag/></d:prop>
<c:filter><c:comp-filter name=\"VCALENDAR\"><c:comp-filter name=\"VEVENT\"><c:time-range start=\"$RANGE_START\" end=\"$RANGE_END\"/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>"

echo "7. Fetch a few events by href (calendar-multiget)"
HREFS=$(response_hrefs "$OUT/06-query-etags.xml" 5)
if [ -n "$HREFS" ]; then
  BODY='<?xml version="1.0" encoding="utf-8"?><c:calendar-multiget xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:getetag/><c:calendar-data/></d:prop>'
  for h in $HREFS; do BODY="$BODY<d:href>$h</d:href>"; done
  req 07-multiget REPORT "$CAL" 1 "$BODY</c:calendar-multiget>"
else
  echo "  (no event hrefs from step 6; skipped)"
fi

echo "8. Events with data in one query (fallback path)"
req 08-query-data REPORT "$CAL" 1 "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<c:calendar-query xmlns:d=\"DAV:\" xmlns:c=\"urn:ietf:params:xml:ns:caldav\"><d:prop><d:getetag/><c:calendar-data/></d:prop>
<c:filter><c:comp-filter name=\"VCALENDAR\"><c:comp-filter name=\"VEVENT\"><c:time-range start=\"$RANGE_START\" end=\"$RANGE_END\"/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>"

echo "9. Incremental sync support (sync-collection)"
req 09-sync-collection REPORT "$CAL" "" '<?xml version="1.0" encoding="utf-8"?>
<d:sync-collection xmlns:d="DAV:"><d:sync-token/><d:sync-level>1</d:sync-level><d:prop><d:getetag/></d:prop></d:sync-collection>'

echo "10. All event ETags without a time range"
req 10-propfind-etags PROPFIND "$CAL" 1 '<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getcontenttype/></d:prop></d:propfind>'

echo
echo "Done. Files are in $OUT (git-ignored; they contain your calendar data)."
