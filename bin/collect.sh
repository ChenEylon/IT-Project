#!/usr/bin/env bash
#
# collect.sh — download one PriceFull sample from the Shufersal price portal
# and store it, unchanged, under raw/ following the project contract.
#
# Contract compliance:
#   - runs from the project root, takes no arguments, returns 0 on success
#   - raw/ is append-only: a file is written only once it is complete
#   - sends a User-Agent and fails loudly instead of leaving an empty or
#     half-written file in raw/
#
# Source : https://prices.shufersal.co.il   (PriceFull files, catID=2)
# Branch : store 001  (storeId=1 on the portal)

set -euo pipefail

LISTING_URL="https://prices.shufersal.co.il/FileObject/UpdateCategory?catID=2&storeId=1"
UA="Mozilla/5.0 (X11; Linux x86_64) IT-Project collect.sh (academic)"

# 1. ask the portal for the current file list
listing="$(curl -s --fail --max-time 60 -A "$UA" "$LISTING_URL")" || {
  echo "collect.sh: ERROR - could not reach the Shufersal portal" >&2
  exit 1
}

# 2. pull the PriceFull link out of the HTML (&amp; -> &)
file_url="$(printf '%s' "$listing" \
  | grep -oiE 'https://[^"]*pricefull[^"]*' \
  | head -1 \
  | sed 's/&amp;/\&/g')"
if [ -z "$file_url" ]; then
  echo "collect.sh: ERROR - no PriceFull link found in the portal response" >&2
  exit 1
fi

# 3. decide where to save it, from the publication time in the file name
stamp="$(printf '%s' "$file_url" | grep -oE '[0-9]{8}-[0-9]{6}' | head -1)"
if [ -z "$stamp" ]; then
  echo "collect.sh: ERROR - could not read the timestamp from the file name" >&2
  exit 1
fi
day="${stamp:0:4}-${stamp:4:2}-${stamp:6:2}"
hhmm="${stamp:9:4}"
out_dir="raw/${day}"
out_file="${out_dir}/${hhmm}.xml"

if [ -e "$out_file" ]; then
  echo "collect.sh: $out_file already exists - nothing to do."
  exit 0
fi

# 4. download to a temp file, move into raw/ only if complete
mkdir -p "$out_dir"
tmp="$(mktemp)"
trap 'rm -f "$tmp" "$tmp.xml"' EXIT
curl -s --fail --max-time 120 -A "$UA" -o "$tmp" "$file_url" || {
  echo "collect.sh: ERROR - download failed" >&2
  exit 1
}
gunzip -c "$tmp" > "$tmp.xml" || {
  echo "collect.sh: ERROR - could not unzip the downloaded file" >&2
  exit 1
}
if [ ! -s "$tmp.xml" ]; then
  echo "collect.sh: ERROR - downloaded file is empty, not storing it" >&2
  exit 1
fi
mv "$tmp.xml" "$out_file"
echo "collect.sh: saved $out_file"
