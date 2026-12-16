#!/bin/sh
# Checks that Mawaqit's live mosque pages still hold a timetable the app can read.
# Run it daily (for example from cron on a build server): a failure means Mawaqit changed its
# pages and the app needs a fix before users notice. Needs only curl and python3.
#   Tools/check-live.sh                 the default mosques
#   Tools/check-live.sh some-mosque     specific Mawaqit slugs
set -eu

# Two mosques in different countries, so one mosque's own mistake can't raise a false alarm.
MOSQUES="${*:-alfarouk-utrecht grande-mosquee-de-paris}"

# Must match MawaqitClient.dataURL(for:), the page the app downloads.
PAGE="https://mawaqit.net/en/m"

CHECK=$(cat <<'PY'
import datetime, json, re, sys
from zoneinfo import ZoneInfo

def fail(message):
    print(message)
    sys.exit(1)

html = sys.stdin.read()
match = re.search(r"confData\s*=\s*\{", html)
if not match:
    fail("no confData on the page: Mawaqit changed its page format")

# Same brace matching as MosquePageParser.extractConfData.
start = match.end() - 1
depth, in_string, escaped, end = 0, False, False, None
for index in range(start, len(html)):
    char = html[index]
    if in_string:
        if escaped:
            escaped = False
        elif char == "\\":
            escaped = True
        elif char == '"':
            in_string = False
        continue
    if char == '"':
        in_string = True
    elif char == "{":
        depth += 1
    elif char == "}":
        depth -= 1
        if depth == 0:
            end = index + 1
            break
if end is None:
    fail("confData never closes")

try:
    conf = json.loads(html[start:end])
except ValueError as error:
    fail(f"confData isn't valid JSON ({error})")

calendar = conf.get("calendar")
if not isinstance(calendar, list) or len(calendar) != 12:
    fail("calendar doesn't have 12 months")

zone = ZoneInfo(conf.get("timezone") or "UTC")
today = datetime.datetime.now(zone)
times = calendar[today.month - 1].get(str(today.day))
if not (isinstance(times, list) and len(times) == 6 and all(re.fullmatch(r"\d{2}:\d{2}", t or "") for t in times)):
    fail(f"today's times aren't six HH:mm values: {times!r}")

iqama = conf.get("iqamaCalendar") or []
note = "" if len(iqama) == 12 else " (no iqama calendar)"
print(f"{conf.get('name', '?')}: today {' '.join(times)}{note}")
PY
)

status=0
for slug in $MOSQUES; do
    if ! html=$(curl -fsS --max-time 30 "$PAGE/$slug"); then
        echo "FAIL $slug: couldn't download $PAGE/$slug"
        status=1
        continue
    fi
    if result=$(printf '%s' "$html" | python3 -I -c "$CHECK"); then
        echo "ok   $slug: $result"
    else
        echo "FAIL $slug: $result"
        status=1
    fi
done
exit $status
