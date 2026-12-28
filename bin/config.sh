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

# The 25-product basket (SOURCE.md, Appendix A)
BASKET="7290110115364 7290110115265 7290000066318 7290000066141 7290000178707
7290100850923 7290000170053 7290112494221 7290000061764 7290116538686
7290000060217 7290000072623 7290005287206 7290000052311 7290000041445
7290005839313 7290000408316 7290000144474 7290000211985 7290008464024
4810168069018 5413149655522 4084500853553 7290000187938 3574669907729"

# Fewer basket products than this in a branch file = something is wrong with it
MIN_PRODUCTS=13

# First day on which all the branches above were collected automatically
BRANCHES_START="2026-12-29"
