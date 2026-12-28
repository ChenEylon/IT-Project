#!/usr/bin/env bash
#
# collect.sh — download today's PriceFull file of every branch in config.sh and
# store all of them, complete, in one new compressed file under raw/.
#
# We keep every product and not only the basket: the basket can then be changed
# later without losing the days that were already collected (README 5.8).
#
# Contract compliance:
#   - runs from the project root, takes no arguments, returns 0 on success
#   - raw/ is append-only: we only add a new file, and only once it is complete
#   - the file is named by the UTC time of the collection: raw/YYYY-mm-dd/HHMM.xml.gz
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
  local branch="$1" url name stamp published found total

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

  # 4. a valid file can still be useless: are our products in it?
  total="$(grep -c '<Item>' "$tmp/sample.xml")" || true
  found="$(grep -oE '<ItemCode>[0-9]+' "$tmp/sample.xml" | cut -d'>' -f2 \
    | grep -cxFf "$tmp/basket.txt")" || true
  if [ "$found" -lt "$MIN_PRODUCTS" ]; then
    log "WARNING - branch $branch: only $found of 25 basket products ($total products in the whole file)"
  fi

  # 5. publication time from the file name, Israel time -> UTC
  stamp="${name: -15}"                                     # 20261228-030000
  published="$(date -u -d "TZ=\"Asia/Jerusalem\" ${stamp:0:8} ${stamp:9:2}:${stamp:11:2}" +%Y-%m-%dT%H:%M:%SZ)"
  {
    echo "<Branch source_file=\"$name\" published_at_utc=\"$published\" content=\"full\">"
    echo "<StoreID>$branch</StoreID>"
    sed '1s/^\xEF\xBB\xBF//' "$tmp/sample.xml"           # the file as published, without the BOM
    echo
    echo "</Branch>"
  } >> "$tmp/branches.xml"
  return 0
}

# one barcode per line, for grep
tr -s ' ' '\n' <<< "$BASKET" > "$tmp/basket.txt"

# names of the complete source files we already have from today and yesterday
# (the portal offers only the latest file, so older days cannot come back)
for day in "$(date -u +%Y-%m-%d)" "$(date -u -d yesterday +%Y-%m-%d)"; do
  for f in "raw/$day/"*.xml.gz; do
    [ -e "$f" ] || continue
    gunzip -c "$f" | grep '<Branch .*content="full"' | cut -d'"' -f2 || true
  done
done > "$tmp/stored.txt"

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
} | gzip -9 > "$tmp/collection.xml.gz"

out_dir="raw/$(date -u +%Y-%m-%d)"
out_file="$out_dir/$(date -u +%H%M).xml.gz"
if [ -e "$out_file" ]; then
  log "ERROR - $out_file already exists, not touching it"
  exit 1
fi
mkdir -p "$out_dir"
mv "$tmp/collection.xml.gz" "$out_file"
chmod 644 "$out_file"
log "saved $out_file ($added branches added, $stored already stored, $failed failed)"
