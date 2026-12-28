#!/usr/bin/env bash
#
# collect.sh — download today's PriceFull file of every branch in config.sh and
# store the 25 basket products of all of them in one new file under raw/.
#
# Contract compliance:
#   - runs from the project root, takes no arguments, returns 0 on success
#   - raw/ is append-only: we only add a new file, and only once it is complete
#   - the file is named by the UTC time of the collection: raw/YYYY-mm-dd/HHMM.xml
#
# The portal publishes one PriceFull per branch per day (around 03:00). We run
# three times a day: a branch that is already stored is skipped, so the later
# runs only fill in what the earlier ones could not get.
#
# Source: https://prices.shufersal.co.il   (PriceFull files, catID=2)

set -euo pipefail
source bin/config.sh

PORTAL="https://prices.shufersal.co.il/FileObject/UpdateCategory?catID=2&storeId="
UA="IT-Project/1.0 (Chen Eylon, Ori Lisser; chen.eylon@post.runi.ac.il; +https://github.com/ChenEylon/IT-Project) curl"

# work in a temporary folder outside raw/; it is deleted when the script ends
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# every message starts with the UTC time, so a gap in the log can be dated
function log {
  echo "$(date -u +%Y-%m-%dT%H:%MZ) collect.sh: $1"
}

# download <url> <output file>: succeeds only if the server answers HTTP 200
function download {
  local code
  code="$(curl -s --retry 3 --retry-delay 10 --max-time 120 --user-agent "$UA" \
    -o "$2" -w '%{http_code}' "$1")" || return 1
  [ "$code" = "200" ]
}

# collect_branch <3-digit branch>: adds the branch to $tmp/branches.xml
# returns 0 = added, 1 = failed, 2 = already stored
function collect_branch {
  local branch="$1" url name stamp published found

  # 1. ask the portal for the branch's file (10# : read 007 as the number 7)
  download "$PORTAL$((10#$branch))" "$tmp/listing.html" || {
    log "ERROR - branch $branch: the portal did not answer"
    return 1
  }
  url="$(grep -oiE 'https://[^"]*pricefull[^"]*' "$tmp/listing.html" \
    | head -1 | sed 's/&amp;/\&/g')" || true
  name="$(printf '%s' "$url" | grep -oE 'PriceFull[0-9]+-[0-9]+-[0-9]+-[0-9]{8}-[0-9]{6}')" || true
  if [ -z "$name" ]; then
    log "ERROR - branch $branch: no PriceFull file on the portal"
    return 1
  fi

  # 2. nothing to do if this exact file is already in raw/
  if grep -qxF "$name" "$tmp/stored.txt"; then
    return 2
  fi

  # 3. download, unzip and check it
  download "$url" "$tmp/sample.gz" || {
    log "ERROR - branch $branch: download failed"
    return 1
  }
  gunzip -c "$tmp/sample.gz" 2>/dev/null | tr -d '\r' > "$tmp/sample.xml" || {
    log "ERROR - branch $branch: the file is not a valid gzip"
    return 1
  }
  if ! grep -q '<Item>' "$tmp/sample.xml" || ! grep -q '</Root>' "$tmp/sample.xml"; then
    log "ERROR - branch $branch: the file is empty or cut in the middle"
    return 1
  fi
  if ! grep -qE "<StoreID>0*$((10#$branch))</StoreID>" "$tmp/sample.xml"; then
    log "ERROR - branch $branch: the file belongs to another branch"
    return 1
  fi

  # 4. keep only the basket products, exactly as published
  awk -v basket="$BASKET" '
    BEGIN { n = split(basket, b, /[ \n]+/); for (i = 1; i <= n; i++) want[b[i]] = 1 }
    /<Item>/     { item = ""; keep = 0; inside = 1 }
    inside       { item = item $0 "\n" }
    /<ItemCode>/ { code = $0; gsub(/<[^>]*>|[ \t]/, "", code); if (code in want) keep = 1 }
    /<\/Item>/   { if (keep) printf "%s", item; inside = 0 }
  ' "$tmp/sample.xml" > "$tmp/items.xml"

  found="$(grep -c '<Item>' "$tmp/items.xml")" || true
  if [ "$found" -lt "$MIN_PRODUCTS" ]; then
    log "WARNING - branch $branch: only $found of 25 basket products ($(grep -c '<Item>' "$tmp/sample.xml") products in the whole file)"
  fi

  # 5. publication time from the file name, Israel time -> UTC
  stamp="${name: -15}"                                     # 20261228-030000
  published="$(date -u -d "TZ=\"Asia/Jerusalem\" ${stamp:0:8} ${stamp:9:2}:${stamp:11:2}" +%Y-%m-%dT%H:%M:%SZ)"
  {
    echo "<Branch source_file=\"$name\" published_at_utc=\"$published\">"
    echo "<StoreID>$branch</StoreID>"
    cat "$tmp/items.xml"
    echo "</Branch>"
  } >> "$tmp/branches.xml"
  return 0
}

# names of all the source files we already have
grep -rhoE 'source_file="[^"]+"' raw --include='*.xml' 2>/dev/null \
  | cut -d'"' -f2 > "$tmp/stored.txt" || true

: > "$tmp/branches.xml"
added=0
stored=0
failed=0
while IFS='|' read -r branch _; do
  result=0
  collect_branch "$branch" < /dev/null || result=$?
  case $result in
    0) added=$((added + 1)) ;;
    2) stored=$((stored + 1)) ;;
    *) failed=$((failed + 1)) ;;
  esac
  sleep 1                                   # be polite to the portal
done <<< "$BRANCHES"

if [ "$added" -eq 0 ]; then
  log "nothing new ($stored already stored, $failed failed)"
  [ "$stored" -gt 0 ]                       # nothing at all = the run failed
  exit
fi

# all the checks passed: build one complete file and only then move it into raw/
{
  echo '<?xml version="1.0" encoding="utf-8"?>'
  echo '<Collection>'
  cat "$tmp/branches.xml"
  echo '</Collection>'
} > "$tmp/collection.xml"

out_dir="raw/$(date -u +%Y-%m-%d)"
out_file="$out_dir/$(date -u +%H%M).xml"
if [ -e "$out_file" ]; then
  log "ERROR - $out_file already exists, not touching it"
  exit 1
fi
mkdir -p "$out_dir"
mv "$tmp/collection.xml" "$out_file"
chmod 644 "$out_file"
log "saved $out_file ($added branches added, $stored already stored, $failed failed)"
