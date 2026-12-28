#!/usr/bin/env bash
#
# analyse.sh — read data/dataset.csv and write our findings to data/findings.json.
#
# Research question: how does the pace of price increases differ from the pace
# of price decreases between branches of the same chain, and which branches lead
# price changes and which follow?
#
# Contract compliance:
#   - runs from the project root, takes no arguments, returns 0 on success
#   - idempotent: the same dataset.csv always gives the same findings.json
#   - every number is computed here from dataset.csv, nothing is typed in by hand
#
# How a price change is found: for each product in each branch we put the samples
# in time order and compare every price to the one before it.
#
# Pace = changes per product per 30 days, so branches that were followed for a
# different number of days or products can still be compared.
#
# Structure of findings.json (each part is a table or a chart on the future site):
#   dataset     what the findings are based on (dates, samples, branches, products)
#   summary     increases vs decreases, all branches together
#   by_region   the same numbers for Tel Aviv and for the north
#   by_branch   the same numbers for each branch
#   lead_follow which branch changed a price first (needs at least 2 branches)
#   by_product  first / last / lowest / highest price of each product
#   changes     every single price change
#   basket      cost of the basket in every sample (line chart)
#
# Lead / follow: the same product moving in the same direction in two or more
# branches within 14 days counts as one shared change. The branch with the
# earliest price_updated_at_utc is first, the others follow it. We do not ask
# for the same price, because different store formats may have different prices.
# Changes made at the same minute are a tie and nobody gets a point.
#
# Tool: jq (reads the CSV lines, computes, writes JSON).

set -euo pipefail
source bin/config.sh

IN="data/dataset.csv"
OUT="data/findings.json"

if [ ! -s "$IN" ]; then
  echo "analyse.sh: ERROR - $IN is missing or empty, run ./bin/normalise.sh first" >&2
  exit 1
fi

# write to a temporary file first, so a failure never leaves half a findings.json
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

tail -n +2 "$IN" | jq -R -n --arg config "$BRANCHES" --argjson window 14 '
  # ---------- helpers ----------
  def round2: . * 100 | round / 100;
  def average: if length == 0 then null else add / length | round2 end;
  def days($from; $to): (($to | fromdate) - ($from | fromdate)) / 86400;

  # One CSV line -> array of fields. normalise.sh puts every field in quotes, so
  # we take what is between the quotes and not what is between the commas: a
  # product name may contain a comma or a doubled quote ("").
  def fields: [match("\"((?:[^\"]|\"\")*)\""; "g").captures[0].string | gsub("\"\""; "\"")];

  # Increases vs decreases. Input: list of changes. $product_days: how many days
  # each product was followed, summed over the products.
  def compare($product_days):
    def side($d):
      map(select(.direction == $d))
      | { count: length,
          average_change_percent: (map(.change_percent) | average),
          per_product_per_30_days:
            (if $product_days > 0 then length / $product_days * 30 * 1000 | round / 1000 else null end) };
    { increases: side("increase"), decreases: side("decrease") }
    | . + { faster_direction:
              (if .increases.count == 0 and .decreases.count == 0 then "no changes yet"
               elif .increases.count > .decreases.count then "increases"
               elif .increases.count < .decreases.count then "decreases"
               else "equal" end) };

  # ---------- region, format and place of each branch (config.sh) ----------
  ($config | split("\n") | map(split("|") | { key: .[0], value: { region: .[1], format: .[2], place: .[3] } })
    | from_entries) as $info

  # ---------- read the table ----------
  | [ inputs | fields
    | if length != 8 then error("a line in dataset.csv does not have 8 columns") else . end
    | { time: .[0], branch: .[2], barcode: .[3], name: .[4], price: (.[6] | tonumber), updated: .[7] }
  ] as $rows

  # ---------- one series per product per branch, in time order ----------
  | ($rows | group_by([.branch, .barcode]) | map(sort_by(.time))) as $series

  # ---------- every price change ----------
  | [ $series[] | . as $s | range(1; length) | $s[. - 1] as $old | $s[.] as $new
      | select($new.price != $old.price)
      | { branch_id: $new.branch, barcode: $new.barcode, product_name: $new.name,
          direction: (if $new.price > $old.price then "increase" else "decrease" end),
          old_price: $old.price, new_price: $new.price,
          change_percent: (($new.price - $old.price) / $old.price * 100 | round2),
          last_seen_old_price_utc: $old.time, first_seen_new_price_utc: $new.time,
          price_updated_at_utc: $new.updated }
    ] | sort_by([.first_seen_new_price_utc, .branch_id, .barcode]) as $changes

  # ---------- how long each product was followed ----------
  | ($series | map({ branch: .[0].branch, days: days(.[0].time; .[-1].time) })) as $followed

  # ---------- products that are in every sample (for a fair basket cost) ----------
  | ($rows | group_by(.branch) | map(
      (map(.time) | unique | length) as $n
      | { key: .[0].branch,
          value: (group_by(.barcode) | map(select(length == $n) | .[0].barcode)) }
    ) | from_entries) as $always

  | ($rows | map(.branch) | unique) as $branches

  # ---------- the same product, same direction, 2+ branches, within 14 days ----------
  | [ $changes | group_by([.barcode, .direction])[] | sort_by([.price_updated_at_utc, .branch_id])
      # cut the list into groups: a new group starts 14 days after the first change
      | reduce .[] as $c ([];
          if length > 0 and days(.[-1][0].price_updated_at_utc; $c.price_updated_at_utc) <= $window
          then .[-1] += [$c] else . + [[$c]] end)
      | .[]
      # each branch once, with its first change in the group
      | group_by(.branch_id) | map(min_by(.price_updated_at_utc))
      | select(length > 1) | sort_by([.price_updated_at_utc, .branch_id])
      | . as $g
      | ($g | map(select(.price_updated_at_utc == $g[0].price_updated_at_utc)) | length) as $first
      | { barcode: $g[0].barcode, product_name: $g[0].product_name, direction: $g[0].direction,
          first_branch: (if $first == 1 then $g[0].branch_id else null end),
          order: ($g | map({ branch_id, old_price, new_price, price_updated_at_utc,
            days_after_first: (days($g[0].price_updated_at_utc; .price_updated_at_utc) | round2) })) }
    ] as $shared

  # ---------- write the findings ----------
  | { dataset: {
        first_sample_utc: ($rows | map(.time) | min),
        last_sample_utc: ($rows | map(.time) | max),
        samples: ($rows | map([.branch, .time]) | unique | length),
        rows: ($rows | length),
        branches: $branches,
        products: ($rows | map(.barcode) | unique | length) },

      summary: (($changes | compare($followed | map(.days) | add)) + {
        products_that_changed: ($changes | map(.barcode) | unique | length),
        products_that_never_changed:
          (($rows | map(.barcode) | unique) - ($changes | map(.barcode) | unique) | length) }),

      by_region: [ ($branches | map($info[.].region) | unique)[] as $r
        | ($branches | map(select($info[.].region == $r))) as $in
        | { region: $r, branches: $in }
          + ($changes | map(select(.branch_id as $x | $in | index($x)))
             | compare($followed | map(select(.branch as $x | $in | index($x)).days) | add)) ],

      by_branch: [ $branches[] as $b
        | { branch_id: $b } + ($info[$b] // {})
          + ($changes | map(select(.branch_id == $b))
             | compare($followed | map(select(.branch == $b).days) | add)) ],

      lead_follow: (
        if ($branches | length) < 2 then
          { status: "not available",
            reason: "the dataset has only one branch; at least two are needed to see who changes a price first" }
        else
          { status: "available",
            shared_changes_count: ($shared | length),
            ties: ($shared | map(select(.first_branch == null)) | length),
            branches: [ $branches[] as $b
              | ($shared | map(select(.first_branch != null and any(.order[]; .branch_id == $b)))) as $mine
              | { branch_id: $b,
                  times_first: ($mine | map(select(.first_branch == $b)) | length),
                  times_later: ($mine | map(select(.first_branch != $b)) | length),
                  average_days_later: ($mine | map(select(.first_branch != $b)
                    | .order[] | select(.branch_id == $b).days_after_first) | average) } ],
            shared_changes: $shared }
        end),

      by_product: ($series | map(
        . as $s
        | { branch_id: .[0].branch, barcode: .[0].barcode, product_name: .[-1].name,
            first_price: .[0].price, last_price: .[-1].price,
            lowest_price: (map(.price) | min), highest_price: (map(.price) | max),
            total_change_percent: ((.[-1].price - .[0].price) / .[0].price * 100 | round2),
            number_of_changes: ($changes
              | map(select(.branch_id == $s[0].branch and .barcode == $s[0].barcode)) | length),
            last_seen_utc: .[-1].time })
        | sort_by([.branch_id, -.number_of_changes, .barcode])),

      changes: $changes,

      basket: ($rows | group_by([.time, .branch]) | map(
        $always[.[0].branch] as $keep
        | map(select(.barcode as $b | $keep | index($b)))
        | { time_utc: .[0].time, branch_id: .[0].branch,
            products: length, cost: (map(.price) | add | if . == null then null else round2 end) }
        | select(.products > 0))) }
' > "$tmp"

mv "$tmp" "$OUT"
trap - EXIT
chmod 644 "$OUT"

jq -r '"analyse.sh: wrote data/findings.json (\(.dataset.samples) samples, \(.summary.increases.count) increases, \(.summary.decreases.count) decreases, \(.dataset.branches | length) branch(es))"' "$OUT"
