#!/usr/bin/env bash
# Fetches Tor bridges for the setup wizard's "Retry with Tor" into assets/tor/bridges.json:
# Tor Project's recommended bridges for Iran (Moat circumvention settings, the API Tor Browser's
# Connection Assist uses; no captcha). Required before building, as pubspec.yaml lists
# assets/tor/. The bridges are only ever in builds, never in the repository.
set -euo pipefail
cd "$(dirname "$0")"

COUNTRY=ir
OUT=../assets/tor/bridges.json
response_file=$(mktemp)
trap 'rm -f "$response_file"' EXIT

curl -fsSL --retry 3 -X POST \
  -H 'Content-Type: application/vnd.api+json' \
  -d "{\"country\":\"$COUNTRY\",\"transports\":[\"webtunnel\",\"obfs4\",\"snowflake\"]}" \
  https://bridges.torproject.org/moat/circumvention/settings \
  --output "$response_file"

# Parse the API's JSON structurally and serialize the output with a JSON encoder.
# Never extract JSON strings with grep: bridge URLs may contain escaped quote characters.
python - "$response_file" "$OUT" "$COUNTRY" <<'PY'
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

response_path, output_path, country = sys.argv[1:]
try:
    payload = json.loads(Path(response_path).read_text(encoding="utf-8"))
except (OSError, UnicodeError, json.JSONDecodeError):
    raise SystemExit("Tor Project returned an invalid JSON response.")

bridge_lines = []

def collect(value):
    if isinstance(value, dict):
        for key, child in value.items():
            if key == "bridge_strings" and isinstance(child, list):
                bridge_lines.extend(item for item in child if isinstance(item, str))
            else:
                collect(child)
    elif isinstance(value, list):
        for child in value:
            collect(child)

collect(payload)
valid = re.compile(r"^(?:webtunnel|obfs4|snowflake)\s+\S+\s+[0-9A-Fa-f]{40}(?:\s|$)")
bridges = sorted({line.strip() for line in bridge_lines if valid.match(line.strip())})

if not bridges:
    raise SystemExit("No valid bridge lines were found in Tor Project's response.")

result = {
    "country": country,
    "fetchedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "bridges": bridges,
}
destination = Path(output_path)
destination.parent.mkdir(parents=True, exist_ok=True)
destination.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

from collections import Counter
counts = Counter(line.split(None, 1)[0] for line in bridges)
print(f"Wrote {len(bridges)} valid bridges to {output_path}:")
for transport, count in sorted(counts.items()):
    print(f"{count} {transport}")
PY
