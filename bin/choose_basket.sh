#!/usr/bin/env bash
#
# choose_basket.sh — choose the products we follow and write bin/basket.txt.
# Was run once, on 2026-12-28. Kept so that the choice can be checked and repeated.
#
# The rule does not look at prices or at whether a price ever changed, because
# picking products that already moved would make prices look more active:
#   1. take every product sold in all the branches of our first complete
#      collection (2026-12-28), and in branch 001 on our first day (2026-11-18)
#   2. sort them by barcode
#   3. take every k-th product, so that about SIZE products are left

set -euo pipefail
export LC_ALL=C

FULL="${1:-raw/2026-12-28/1126.xml.gz}"
FIRST="raw/2026-11-18/0300.xml"
EMPTY="001"          # its file on 2026-12-28 is almost empty (README 5.6)
SIZE=1000

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# lines of "branch barcode", once for each product in each branch
gunzip -c "$FULL" | awk -v empty="$EMPTY" '
  /<Branch /   { new = 1 }
  /<StoreID>/  { if (new) { gsub(/<[^>]*>|[ \t\r]/, ""); store = $0; new = 0 } }
  /<ItemCode>/ { gsub(/<[^>]*>|[ \t\r]/, ""); if (store != empty) print store, $0 }
' | sort -u > "$tmp/pairs.txt"
branches="$(cut -d' ' -f1 "$tmp/pairs.txt" | sort -u | wc -l)"

# 1. in all the branches, and in branch 001 on the first day
cut -d' ' -f2 "$tmp/pairs.txt" | sort | uniq -c \
  | awk -v n="$branches" '$1 == n { print $2 }' | sort > "$tmp/everywhere.txt"
awk '/<ItemCode>/ { gsub(/<[^>]*>|[ \t\r]/, ""); print }' "$FIRST" | sort -u > "$tmp/first.txt"
comm -12 "$tmp/everywhere.txt" "$tmp/first.txt" > "$tmp/common.txt"

# 2 + 3. every k-th product of the sorted list
total="$(wc -l < "$tmp/common.txt")"
step=$((total / SIZE))
[ "$step" -ge 1 ] || step=1
awk -v k="$step" 'NR % k == 1 || k == 1' "$tmp/common.txt" > bin/basket.txt

echo "choose_basket.sh: $branches branches, $total products in all of them, every ${step}th -> $(wc -l < bin/basket.txt) products in bin/basket.txt"
