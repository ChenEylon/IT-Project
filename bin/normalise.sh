#!/usr/bin/env bash
#
# normalise.sh — build data/dataset.csv from every sample under raw/.
#
# Contract compliance:
#   - runs from the project root, takes no arguments, returns 0 on success
#   - idempotent: deletes data/dataset.csv and rebuilds it from raw/ only,
#     so two runs on the same raw/ give exactly the same file
#   - never touches raw/ (read only)
#   - handles compressed samples (.xml.gz) as well as plain .xml
#
# raw/ holds two kinds of files:
#   - until 2026-12-28: one full PriceFull file of branch 001, named by its
#     publication time in Israel time
#   - since then: one file per collection with all the branches; every <Branch>
#     carries its own publication time in UTC
# The basket products are picked here, so changing the basket in basket.txt and
# running this script again rebuilds the whole table with the new basket.
#
# Output schema (SOURCE.md, section 3):
#   collected_at_utc,chain,branch_id,barcode,product_name,unit,price,price_updated_at_utc
#
# Tools: awk (pull fields out of the XML), date (Israel time -> UTC),
#        jq (write correct CSV, with quoting), sort (stable row order).

set -euo pipefail

OUT="data/dataset.csv"
HEADER="collected_at_utc,chain,branch_id,barcode,product_name,unit,price,price_updated_at_utc"

# the basket and the branches
source bin/config.sh

# (a) start clean: remove the old dataset if it exists
rm -f "$OUT"
mkdir -p data

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/rows.tsv"

# (b) go over every sample file in raw/ (plain or gzipped)
for f in raw/*/*.xml raw/*/*.xml.gz; do
  [ -e "$f" ] || continue

  day="$(basename "$(dirname "$f")")"          # 2026-11-18
  name="$(basename "$f")"                       # 0300.xml
  hhmm="${name%%.*}"                            # 0300

  # publication time of the old one-branch files: folder date + file time,
  # Israel time -> UTC (in the new files awk replaces it, see <Branch below)
  collected="$(date -u -d "TZ=\"Asia/Jerusalem\" $day ${hhmm:0:2}:${hhmm:2:2}" +%Y-%m-%dT%H:%M:%SZ)"

  # read the file (unzip on the fly if needed)
  if [[ "$f" == *.gz ]]; then reader="gunzip -c"; else reader="cat"; fi

  # one TSV line per basket product:
  # collected, chain, branch, barcode, name, unit, price, price_update_time (Israel)
  $reader "$f" | awk -v collected="$collected" -v basket="$BASKET" \
      -v min="$MIN_PRODUCTS" -v file="$f" '
    BEGIN {
      FS = "\t"; OFS = "\t"
      n = split(basket, b, /[ \n]+/)
      for (i = 1; i <= n; i++) if (b[i] != "") want[b[i]] = 1
    }
    function val(line) {               # text between > and </
      sub(/^[^>]*>/, "", line); sub(/<\/.*$/, "", line)
      gsub(/&quot;/, "\"", line); gsub(/&apos;/, "\047", line)
      gsub(/&lt;/, "<", line); gsub(/&gt;/, ">", line); gsub(/&amp;/, "\\&", line)
      return line
    }
    # a file without the basket products must not pass silently (README 5.6);
    # partial = the first collection of 2026-12-28, stored with the old basket only
    function check() {
      if (store != "" && !partial && found < min)
        print "normalise.sh: WARNING - " file " branch " store ": only " found + 0 " basket products" > "/dev/stderr"
      found = 0
    }
    { sub(/\r$/, "") }
    /<Branch /           { check(); store = ""; partial = ($0 !~ /content="full"/); collected = $0
                           sub(/.*published_at_utc="/, "", collected); sub(/".*/, "", collected) }
    /<StoreID>/          { store = sprintf("%03d", val($0)) }
    /<Item>/             { code = nm = qty = uq = price = upd = "" }
    /<ItemCode>/         { code  = val($0) }
    /<ItemName>/         { nm    = val($0) }
    /<Quantity>/         { qty   = val($0) }
    /<UnitQty>/          { uq    = val($0) }
    /<ItemPrice>/        { price = val($0) }
    /<PriceUpdateTime>/  { upd   = val($0) }
    /<\/Item>/ {
      if (code in want) {
        q = qty; sub(/\.0+$/, "", q)              # 439.00 -> 439
        print collected, "shufersal", store, code, nm, q " " uq, price, upd
        found++
      }
    }
    END { check() }' >> "$tmp/rows.tsv"
done

# price_updated_at_utc: convert every Israel-time timestamp to UTC in one go
cut -f8 "$tmp/rows.tsv" \
  | sed 's/T/ /; s/^/TZ="Asia\/Jerusalem" /' \
  | date -u -f - +%Y-%m-%dT%H:%M:%SZ > "$tmp/upd_utc.txt"
cut -f1-7 "$tmp/rows.tsv" | paste - "$tmp/upd_utc.txt" > "$tmp/rows_utc.tsv"

# (b) merge everything into one table: jq writes each line as proper CSV,
#     sort puts the rows in a fixed order (time, branch, barcode) and -u drops
#     a row that was stored twice
{
  echo "$HEADER"
  jq -R -r 'split("\t") | @csv' "$tmp/rows_utc.tsv" | sort -u
} > "$OUT"

echo "normalise.sh: wrote $OUT ($(($(wc -l < "$OUT") - 1)) rows)"
