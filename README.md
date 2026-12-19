# IT Project

- Chen Eylon
- Ori Lisser

https://github.com/ChenEylon/IT-Project

## 1. What we collect and why

Shufersal's full price files (`PriceFull`) from its public price-transparency portal. We track a fixed basket of 25 national-brand products across six Shufersal branches, to compare how fast prices go up versus down between branches of the same chain, and which branches lead price changes and which follow. Full details: [SOURCE.md](SOURCE.md).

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

The portal publishes one price file per day (around 03:30), so later runs on the same day correctly skip it instead of saving a duplicate.

### Building the dataset

```
./bin/normalise.sh
```

Deletes `data/dataset.csv` and rebuilds it from every sample in `raw/` (plain `.xml` or gzipped `.xml.gz`). It keeps only the 25 basket products, converts all times from Israel time to UTC, writes the CSV with `jq` (correct quoting for Hebrew names that contain `"`) and orders the rows with `sort`. Running it twice gives the same file. Verified on the server on Dec 19, 2026: 20 samples, 484 rows (see 5.4).

### Checking for missing samples

```
./bin/gaps.sh
```

Compares the days that should have a sample (one per day since automated collection started on Dec 4, 2026; cron runs at 06:00, 12:00 and 18:00 UTC) with the folders that exist in `raw/`, and prints every day that has none. On Dec 19, 2026 it reported: `no gaps from 2026-12-04 to 2026-12-19`.

## 4. Findings

Not yet. `dataset.csv` is now built from the collected files (Dec 19, 2026); analysis starts with `analyse.sh`.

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

## 6. What we would do differently

To be completed at the end of the semester.
