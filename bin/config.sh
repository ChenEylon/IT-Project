#!/usr/bin/env bash
#
# config.sh — what we follow: the branches and the basket.
# Not run by itself. The other scripts load it with: source bin/config.sh
# (one place for both lists, so all the scripts always agree)

# One branch per line: number|region|store format|place
#
# Each region has the same mix of formats (2 of one, 1 of the other is as close
# as the north allows), because Shufersal may price its formats differently and
# we want to compare places, not formats.
# 001 is our first branch. Since 2026-12-27 its published file is almost empty
# (see README 5.6); we keep asking for it in case it returns.
BRANCHES="001|Tel Aviv|Sheli|Ben Yehuda, Tel Aviv
007|Tel Aviv|Sheli|Arlozorov, Tel Aviv
011|Tel Aviv|Sheli|Nordau, Tel Aviv
229|Tel Aviv|Deal|Yigal Alon, Tel Aviv
232|North|Sheli|Ramat Razim, Tzfat
097|North|Deal|Big, Kiryat Shmona
339|North|Deal|HaAmakim, Tiberias"

# The basket: one barcode per line in basket.txt, chosen by choose_basket.sh
BASKET="$(cat bin/basket.txt)"
BASKET_SIZE="$(wc -l < bin/basket.txt)"

# Fewer basket products than half in a branch file = something is wrong with it
MIN_PRODUCTS=$((BASKET_SIZE / 2))

# First day on which all the branches above were collected automatically
BRANCHES_START="2026-12-29"
