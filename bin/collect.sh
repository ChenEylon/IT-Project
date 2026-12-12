#!/usr/bin/env bash
#
# collect.sh — download one PriceFull sample from the Shufersal price portal
# and store it, unchanged, under raw/ following the project contract.
#
# Contract compliance:
#   - runs from the project root, takes no arguments, returns 0 on success
#   - raw/ is append-only: a file is written only once it is complete and valid
#   - fails loudly instead of leaving an empty or half-written file in raw/
#
# Source : https://prices.shufersal.co.il   (PriceFull files, catID=2)
# Branch : store 001  (storeId=1 on the portal)

set -euo pipefail

LISTING_URL="https://prices.shufersal.co.il/FileObject/UpdateCategory?catID=2&storeId=1"
UA="IT-Project/1.0 (Chen Eylon, Ori Lisser; chen.eylon@post.runi.ac.il; +https://github.com/ChenEylon/IT-Project) curl"

# work in a temporary folder outside raw/; it is deleted when the script ends
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. ask the portal for the current file list
code="$(curl -s --retry 3 --retry-delay 10 --max-time 60 --user-agent "$UA" \
  -o "$tmp/listing.html" -w '%{http_code}' "$LISTING_URL")" || {
  echo "collect.sh: ERROR - could not reach the Shufersal portal" >&2
  exit 1
}
if [ "$code" != "200" ]; then
  echo "collect.sh: ERROR - portal answered HTTP $code, not 200" >&2
  exit 1
fi

# 2. pull the PriceFull link out of the HTML (&amp; -> &)
file_url="$(grep -oiE 'https://[^"]*pricefull[^"]*' "$tmp/listing.html" \
  | head -1 \
  | sed 's/&amp;/\&/g')" || true
if [ -z "$file_url" ]; then
  echo "collect.sh: ERROR - no PriceFull link found in the portal response" >&2
  exit 1
fi

# 3. decide where to save it, from the publication time in the file name
stamp="$(printf '%s' "$file_url" | grep -oE '[0-9]{8}-[0-9]{6}' | head -1)" || true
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

# 4. download the file into the temporary folder (outside raw/)
code="$(curl -s --retry 3 --retry-delay 10 --max-time 120 --user-agent "$UA" \
  -o "$tmp/sample.gz" -w '%{http_code}' "$file_url")" || {
  echo "collect.sh: ERROR - download failed" >&2
  exit 1
}
if [ "$code" != "200" ]; then
  echo "collect.sh: ERROR - download answered HTTP $code, not 200" >&2
  exit 1
fi

# 5. check the file before it goes into raw/
gunzip -c "$tmp/sample.gz" > "$tmp/sample.xml" || {
  echo "collect.sh: ERROR - could not unzip the downloaded file" >&2
  exit 1
}
if [ ! -s "$tmp/sample.xml" ]; then
  echo "collect.sh: ERROR - downloaded file is empty, not storing it" >&2
  exit 1
fi
if ! grep -q '<Item>' "$tmp/sample.xml"; then
  echo "collect.sh: ERROR - file has no <Item> records, not storing it" >&2
  exit 1
fi
if ! grep -q '<StoreID>001</StoreID>' "$tmp/sample.xml"; then
  echo "collect.sh: ERROR - file is not for branch 001, not storing it" >&2
  exit 1
fi

# 6. all checks passed: move the file into raw/
mkdir -p "$out_dir"
mv "$tmp/sample.xml" "$out_file"
echo "collect.sh: saved $out_file"
