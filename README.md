# IT Project

- Chen Eylon
- Ori Lisser

https://github.com/ChenEylon/IT-Project

## 1. What we collect and why

Shufersal's full price files (`PriceFull`) from its public price-transparency portal. We track a basket of 1,139 products (chosen by a fixed rule, see 5.8) across seven Shufersal branches (four in Tel Aviv, three in the north), to compare how fast prices go up versus down between branches of the same chain, and which branches lead price changes and which follow. Full details: [SOURCE.md](SOURCE.md).

## 2. Schema

One row per product, per branch, per collection: `collected_at_utc, chain, branch_id, barcode, product_name, unit, price, price_updated_at_utc`. Column definitions and units: [SOURCE.md, section 3](SOURCE.md#3-schema-datasetcsv).

## 3. How to run the project

### Collection on the course server

Since Dec 4, 2026, collection runs automatically on the course server (`194.153.101.137`), in the home directory of user `chen.eylon`.

**Copy the project to the server** (from our VM):

```
rsync -av ~/IT-Project/ chen.eylon@194.153.101.137:~/IT-Project/
```

**cron line** (set with `EDITOR=nano crontab -e`):

```
0 8,14,20 * * * cd ~/IT-Project && ./bin/collect.sh >> ~/collect.log 2>&1
```

- Three runs a day (morning, midday, evening), as planned in SOURCE.md.
- `cd ~/IT-Project` first, because every script in `bin/` runs from the project root.
- All output and errors are appended to `~/collect.log`.

**Verification (Dec 4, 2026).** A manual run on the server saved a new file:

```
$ ./bin/collect.sh
collect.sh: saved raw/2026-12-04/0331.xml
```

The first scheduled run, at 14:00, then wrote to the log by itself:

```
$ cat ~/collect.log
collect.sh: raw/2026-12-04/0331.xml already exists - nothing to do.
```

The portal publishes one price file per branch per day (around 03:00-04:30). A branch file that is already in `raw/` is skipped, so the later runs of the day only fill in branches that the earlier ones could not get.

**Since Dec 28, 2026** `collect.sh` collects all the branches listed in `bin/config.sh` (see 5.7). Each run writes one file, `raw/YYYY-mm-dd/HHMM.xml.gz`, named by the UTC time of the collection, with the complete file of every branch (why complete: 5.8). Every line in `collect.log` now starts with the UTC time.

**Updating the server** after a change in `bin/`: `cd ~/IT-Project && git pull`.

### Building the dataset

```
./bin/normalise.sh
```

Deletes `data/dataset.csv` and rebuilds it from every sample in `raw/` (plain `.xml` or gzipped `.xml.gz`). It keeps only the products listed in `bin/basket.txt`, converts all times from Israel time to UTC, writes the CSV with `jq` (correct quoting for Hebrew names that contain `"`) and orders the rows with `sort`. Running it twice gives the same file. Verified on the server on Dec 19, 2026: 20 samples, 484 rows (see 5.4).

### Checking for missing samples

```
./bin/gaps.sh
```

Compares the days that should have a sample (one per day since automated collection started on Dec 4, 2026; cron runs at 06:00, 12:00 and 18:00 UTC) with the folders that exist in `raw/`, and prints every day that has none. On Dec 19, 2026 it reported: `no gaps from 2026-12-04 to 2026-12-19`.

### Analysing the data

```
./bin/analyse.sh
```

Reads `data/dataset.csv` and writes `data/findings.json`: every price change, the pace and size of increases vs decreases (overall, by region and by branch), which branch changed a price first, a table of products and the cost of the basket over time. How each number is defined is explained at the top of the script.

### Running everything in Docker

```
docker build -t it-project .
docker run --rm it-project
```

Runs `collect.sh`, `normalise.sh` and `analyse.sh` one after the other, on the samples that are in `raw/` when the image is built plus the one collected now.

## 4. Findings

`analyse.sh` computes them into `data/findings.json`. Until Dec 28, 2026 we have one branch (001) only, so for that period we can compare increases with decreases but not branches with each other. The comparison between branches, and who leads and who follows, starts from Dec 28, 2026. We will write the conclusions here once enough days have been collected.

## 5. What broke and how we dealt with it

### 5.1 rsync to the course server failed: `Permission denied` (Dec 4, 2026)

- **What we saw:** the first `rsync` to the server ended with `Permission denied (publickey,password)` and `rsync error: unexplained error (code 255)`. We were never asked for a password in the terminal.
- **Diagnosis:** the output also showed `ksshaskpass: Unable to parse phrase ...`. Our VM runs KDE, which sets `ksshaskpass` as the SSH password helper, so ssh tried to ask for the password in a GUI popup. The popup did not work, ssh sent three empty attempts, and the server refused the login. Running `unset SSH_ASKPASS` alone did not help.
- **Fix:** prefix the command so the password is asked in the terminal:
  ```
  SSH_ASKPASS_REQUIRE=never DISPLAY= rsync -av ~/IT-Project/ chen.eylon@194.153.101.137:~/IT-Project/
  ```
  The same prefix works for `ssh`.
- **Why this fix:** `SSH_ASKPASS_REQUIRE=never` tells ssh never to use a GUI helper, and an empty `DISPLAY` removes the graphical session it would fall back to. It only affects that one command and changes nothing on the server.

### 5.2 The course server runs on Israel time, not UTC (Dec 4, 2026)

- **What we saw:** `date` on the server printed `Fri 04 Dec 2026 11:50:03 IST`.
- **Cause:** the server's clock is set to Israel time, and cron schedules jobs by the server's clock, while the project contract requires UTC.
- **Fix:** the planned 06:00 / 12:00 / 18:00 UTC were converted to Israel time, giving `0 8,14,20 * * *`.
- **Why this fix:** we cannot change the server's time zone, and converting the hours keeps the runs at the planned UTC times. **Known limitation:** when Israel switches to daylight saving time (IDT, UTC+3), the runs will move one hour earlier in UTC unless we update the line.

### 5.3 The server was still running the old `collect.sh` (found Dec 19, 2026)

- **What we saw:** running `git pull` on the server listed `bin/collect.sh` as changed (56 lines), meaning the server copy was older than GitHub. After the pull, `grep -c retry bin/collect.sh` returned 2.
- **Cause:** the robust version of `collect.sh` (retries, timeouts, User-Agent, file checks) was pushed to GitHub on Dec 12, but the copy on the server was never updated, so cron kept running the old script for a week.
- **Fix:** ran `git pull` inside `~/IT-Project` on the server. From now on we update the server with `git pull` after every change to `bin/`.
- **Why this fix:** the server copy is a git clone, so `git pull` brings exactly the committed version and does not touch the samples that cron saved in `raw/`, since they are not committed.

### 5.4 One basket product disappeared from branch 001 (found Dec 19, 2026)

- **What we saw:** `normalise.sh` produced 484 rows instead of the expected 500 (20 samples x 25 products). Counting rows per sample showed 25 products in every November sample and 24 in every sample since Dec 4.
- **Diagnosis:** comparing the barcodes showed that `7290000170053` (Elite Para milk chocolate 100 g) is missing from every file since Dec 4. Searching the Dec 19 file for the product name found other Para chocolates (dark, white, a 4x100 g pack) but not the single 100 g milk bar under any barcode.
- **Cause:** most likely the branch stopped selling this item; we found no sign that it was only given a new barcode.
- **Fix:** none in the data. Following SOURCE.md, a missing product is missing and we do not fill it in. The basket keeps 25 barcodes, so the product will reappear automatically if the branch sells it again.
- **Why this fix:** filling the gap by hand or by estimate would break the rule that every value comes from a real sample; replacing the product mid-semester would break the comparison over time.

### 5.5 Six days without samples, Dec 20-25, 2026 (found Dec 28, 2026)

- **What we saw:** there is no folder in `raw/` for Dec 20 to Dec 25. Samples exist up to Dec 19 and again from Dec 26.
- **Diagnosis:** `collect.log` has no line at all for these days. `collect.sh` writes a line on every run, also when it fails, so it was not started. Collection came back on Dec 26 without any change on our side. The server itself was up (`uptime -s`: since Jul 22, 2026) and so was its cron service (`systemctl status cron`: running since the same day).
- **Cause:** not found. We ruled out the server being down, the cron service being stopped, and a failure inside `collect.sh`.
- **Fix:** the days cannot be recovered (the portal offers only the current day) and we do not fill them in. Every log line now starts with the UTC time, so the next gap can be dated.
- **Why this fix:** missing is missing, by our contract. We noticed only after a week because nobody ran `gaps.sh`; it should be run at least twice a week.

### 5.6 Branch 001 files without our products, since Dec 27, 2026 (found Dec 28, 2026)

- **What we saw:** the files of Dec 27 and 28 were saved normally, but `normalise.sh` produced no rows from them and said nothing.
- **Diagnosis:** the files hold 914 products instead of about 6,460 and none of the 25 basket products (Dec 26: 6,458 products, 24 of the basket). The portal itself shows a 46 KB file for branch 001 on Dec 28, while our other branches have 250-414 KB, so our download was complete.
- **Cause:** Shufersal publishes an almost empty file for this branch. We do not know why (a closing or renovated store, or a fault on their side).
- **Fix:** `collect.sh` and `normalise.sh` now print a WARNING when a branch file has fewer than half of the basket products, and we collect other branches too (5.7). We keep asking for branch 001 in case it returns.
- **Why this fix:** a file can be valid and still useless to us. Checking for our own products catches that; checking only that the file is not empty did not.

### 5.7 We collected one branch instead of several (fixed Dec 28, 2026)

- **What we saw:** our research question compares branches, and SOURCE.md planned six, but `collect.sh` was written for branch 001 only and was never extended. `findings.json` therefore had no answer to who leads and who follows.
- **Cause:** we started with one branch to check that downloading works, and did not return to it. The gap was noticed on Dec 19 and postponed.
- **Fix:** `bin/config.sh` now lists the branches and the basket, and `collect.sh` goes over all of them. Three branches in the north were added, and one of the Tel Aviv branches is of the Deal format, so that both regions have both store formats.
- **Why this fix:** one list in one file means a branch can be added without touching the scripts. **Limitation:** the comparison between branches has data only from Dec 28, 2026.

### 5.8 The price of our basket never moves (found Dec 28, 2026)

- **What we saw:** the first run of `analyse.sh` on all the real data gave 0 increases and 0 decreases, over 21 daily samples of branch 001 from Nov 18 to Dec 26.
- **Diagnosis:** the script is not the problem. We compared the full files of Nov 18 and Dec 26 for all the products that appear in both:

  | | products | price went up | price went down |
  |---|---|---|---|
  | our basket | 24 | 0 | 0 |
  | the whole branch | 6,154 | 75 | 202 |

  So prices do move, only not in our 25 products. In the November files most of them have a `PriceUpdateTime` from 2024 or 2025.
- **Cause:** we chose well-known national brands and assumed that their prices move, without checking it.
- **Fix:** `collect.sh` now stores the complete file of every branch, compressed, about 2.1 MB a day for all of them, and the basket was replaced by 1,139 products. `bin/choose_basket.sh` chose them: out of the products sold in all the branches, sorted by barcode, it takes every k-th one.
- **Why this fix:** the days cannot be collected again, so we first stopped losing data and then chose. The old files of branch 001 are complete too, so the new basket also covers Nov 18 to Dec 26. The rule does not look at prices: picking products that already changed would be easier, but it would make prices look more active than they are. We did not take all the products because the table would grow to hundreds of MB.

## 6. What we would do differently

To be completed at the end of the semester.
