#!/usr/bin/env bash
#
# gaps.sh — report sample files that should be in raw/ but are missing.
#
# Contract compliance: runs from the project root, takes no arguments,
# returns 0 on success, only reads raw/ (never writes to it).
#
# What "expected" means, from SOURCE.md, README.md and our cron line:
#   - automated collection started on the course server on 2026-12-04
#   - cron runs collect.sh three times a day:
#         0 8,14,20 * * *   (server clock = Israel time)  = 06:00, 12:00, 18:00 UTC
#   - the portal publishes ONE PriceFull file per day (around 03:00-04:30),
#     so the three daily runs should leave exactly one file in raw/YYYY-mm-dd/
#     (the 2nd and 3rd runs find it already there and skip it).
# So: every day from the start date until today must have a raw/<day>/ folder
# with at least one sample in it. A day without one is a gap.
# From BRANCHES_START (config.sh) we follow several branches, and a day must
# have every one of them; a branch that is missing on a day is a gap too.

set -euo pipefail
source bin/config.sh

START="2026-12-04"                 # first day of automated collection
RUN_HOURS="06:00, 12:00, 18:00"    # cron runs, in UTC
FIRST_RUN="08:00"                  # first daily run, server (Israel) clock

# last day that should already have a file: today if the first run already
# happened (Israel time, like cron on the server), otherwise yesterday
now_hm="$(TZ=Asia/Jerusalem date +%H:%M)"
if [[ "$now_hm" > "$FIRST_RUN" || "$now_hm" == "$FIRST_RUN" ]]; then
  end="$(TZ=Asia/Jerusalem date +%Y-%m-%d)"
else
  end="$(TZ=Asia/Jerusalem date -d yesterday +%Y-%m-%d)"
fi

missing=0
missing_branches=0
day="$START"
while [[ "$day" < "$end" || "$day" == "$end" ]]; do
  # is there at least one sample (plain or gzipped) for this day?
  found="no"
  for f in "raw/$day/"*.xml "raw/$day/"*.xml.gz; do
    [ -e "$f" ] && found="yes"
  done
  if [ "$found" = "no" ]; then
    echo "missing: raw/$day/ — no file from the cron runs at $RUN_HOURS UTC"
    missing=$((missing + 1))
  elif [[ "$day" > "$BRANCHES_START" || "$day" == "$BRANCHES_START" ]]; then
    # the branches that are in this day's files (zcat -f also reads plain files)
    present="$(zcat -f "raw/$day/"* | grep -oE '<StoreID>[0-9]+' | sort -u)" || true
    while IFS='|' read -r branch _; do
      if ! grep -qxF "<StoreID>$branch" <<< "$present"; then
        echo "missing: branch $branch on $day"
        missing_branches=$((missing_branches + 1))
      fi
    done <<< "$BRANCHES"
  fi
  day="$(date -d "$day + 1 day" +%Y-%m-%d)"
done

if [ "$missing" -eq 0 ] && [ "$missing_branches" -eq 0 ]; then
  echo "gaps.sh: no gaps from $START to $end"
else
  echo "gaps.sh: $missing missing day(s) and $missing_branches missing branch file(s) between $START and $end"
fi
