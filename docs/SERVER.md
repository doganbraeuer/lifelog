# Test server

How the test server for real testers is set up and run (since 2026-11-22).
No secrets in this file: the repository is public. Access data lives in the
team's password manager only.

## Overview

| Part | What |
|---|---|
| Machine | netcup VPS 1000 G12.5 (4 vCPU AMD EPYC Rome, 8 GB RAM, 128 GB SSD), location EU, monthly contract; data processing agreement (Art. 28 GDPR) signed in the netcup CCP |
| System | Debian 13, automatic security updates (`unattended-upgrades`), 2 GB swap |
| Address | `https://lifelog-test.duckdns.org` (DuckDNS, A and AAAA record) |
| Database | MongoDB Atlas, own project `lifelog-test`, M0 cluster in Frankfurt, database `lifelog_test`; user `lifelog-server` with `readWrite` and user `lifelog-backup` with `read`, both on that database only; network access only from the server's IPv4 address |
| Backup | nightly at about 03:15, encrypted with `age`, kept 14 days on the server (below) |
| Model | Gemini API, paid tier (Google does not use the content to improve its products), spend cap 20 € per month; key restricted to the Gemini API and to the server's IPv4 and IPv6 address |
| Second reading model | Anthropic API (Claude, `ANTHROPIC_API_KEY`), since 2026-12-12: reads photos and scans a second time, only for users with consent version `2026-12-12` or later (docs/API.md, "Second reading model"); monthly limit of the Anthropic workspace set, managed by Dogan |

```
App ──HTTPS──▶ Caddy :443 ──▶ lifelog-server 127.0.0.1:8080 ──▶ MongoDB Atlas (TLS)
                (Let's Encrypt,                              └──▶ Gemini API (TLS)
                 HSTS)                                         └──▶ Anthropic API (TLS), second reading model
                                                               └──▶ tesseract, pdftotext, ffmpeg (local)
```

## Security measures

- **SSH:** key only (`PasswordAuthentication no`, `KbdInteractiveAuthentication no`), no root login, `AllowUsers` whitelist; file `/etc/ssh/sshd_config.d/10-lifelog-hardening.conf` (read before other drop-ins, the first value wins).
- **Firewall (ufw):** incoming denied except 22 (rate limit: 6 connections in 30 s per address), 80 (Let's Encrypt, redirect) and 443; IPv4 and IPv6.
- **Services** run as the system user `lifelog` (no login shell) with systemd sandboxing: `ProtectSystem=strict`, `ProtectHome`, `PrivateTmp`, `PrivateDevices`, `NoNewPrivileges`, restricted address families. Programs and models belong to root; `lifelog` can run them but not change them.
- **Secrets** in `/etc/lifelog/lifelog.env`, owner root, mode 600. systemd reads it as root (`EnvironmentFile=`) and hands the values to the process; the service user cannot read the file.
- **Backend** listens on 127.0.0.1 only; Caddy is the only way in. `TRUSTED_PROXIES=127.0.0.1,::1`, so the failed-login lock counts the real client address (`x_forwarded_for=true` in the log).
- **Caddy** sets `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, removes the `Server` header and refuses request bodies over 30 MB. Port 80 has its own `http://` block that only redirects to HTTPS (308) and removes the `Server` header too; without it Caddy's automatic redirect sent `Server: Caddy` (found by Dylan's check on 2026-11-24).
- **Backups** are encrypted on the server with a public `age` key; the private key is not on the server (below). A stolen backup cannot be read, also not by someone who controls the server.

## Files

| Path | What |
|---|---|
| `/opt/lifelog/bin/lifelog-server`, `lifelog-users`, `lifelog-speechcheck` | the programs, built on a Mac or a Windows PC (below) |
| `/etc/lifelog/lifelog.env` | configuration and secrets (root, 600) |
| `/etc/systemd/system/lifelog.service` | the backend service |
| `/etc/caddy/Caddyfile` | reverse proxy and TLS |
| `/usr/local/bin/lifelog-users` | wrapper: runs `lifelog-users` with the configuration, as the calling user (audit log) |
| `/etc/systemd/system/whisper.service`, `/opt/lifelog/whisper/` | whisper-server, **disabled**: too slow without a GPU (docs/speech/README.md) |
| `/opt/lifelog/bin/lifelog-server.prev` | the previous backend, for a rollback (see deploying) |
| `/usr/local/bin/lifelog-backup` | backup script (below) |
| `/etc/systemd/system/lifelog-backup.service`, `lifelog-backup.timer` | runs the backup every night |
| `/etc/lifelog-backup/mongodump.yaml` | URI and password of the Atlas user `lifelog-backup` (root:lifelog-backup, 640) |
| `/etc/lifelog-backup/recipient.txt` | public `age` key the backups are encrypted with |
| `/var/backups/lifelog/` | the encrypted backups (lifelog-backup, 700) |
| `/var/lib/lifelog/files/` | original files, encrypted (lifelog, 750; only once switched on, below) |

Configuration in `lifelog.env` (values in the password manager):

```
MONGODB_URI=…
MONGODB_DB=lifelog_test
GEMINI_API_KEY=…
GEMINI_MODEL=gemini-3.1-flash-lite
GEMINI_FALLBACK_MODEL=gemini-3.8-flash
SPEECH_ENGINE=gemini
ADDRESS=127.0.0.1
PORT=8080
TRUSTED_PROXIES=127.0.0.1,::1
ANTHROPIC_API_KEY=…
SECOND_MODEL=claude-sonnet-5-5
SECOND_MODEL_CONSENT=2026-12-12
TESSERACT_SECOND_LANG=deu_best
```

`TESSERACT_SECOND_LANG` needs a file of its own
([below](#the-second-language-of-the-ocr)).

`SECOND_MODEL` and `SECOND_MODEL_CONSENT` are the defaults of
`backend/internal/config` and may be left out. If set,
`SECOND_MODEL_CONSENT` must be a valid date `YYYY-MM-DD`, not earlier than
`2026-12-12` (the first consent text that names Anthropic); otherwise the
backend does not start. Without `ANTHROPIC_API_KEY` the second reading
model is off.

`GEMINI_MODEL` is Flash-Lite since 2026-11-22: that evening gemini-3.8-flash
answered 503, gemini-3.6-flash took 49 s and gemini-3.5-flash did not answer
within 60 s for the prompt „Antworte nur mit OK.“, while Flash-Lite took 4 s.
Reading with Flash-Lite was checked on two demo documents (5 of 5 and 4 of 4
values confirmed by OCR). Measured since with `cmd/readcheck` on synthetic
lab reports: [2026-12-02](ocr/2026-12-02-models.md) (Flash-Lite read 52 of
52 values of the PDF and 39 of 40 of the photo right),
[2026-12-11](ocr/2026-12-11-claude.md) and 2026-12-12
([full text](ocr/2026-12-12-claude.md),
[values only](ocr/2026-12-12-claude-values.md)) together with the second
reading model, and [2026-12-16](ocr/2026-12-16-material.md) and
[2026-12-26](ocr/2026-12-26-blood-urine.md) (blood and urine).

## Accounts and access

| Where | Who | Rights |
|---|---|---|
| Server (SSH) | `dogan`, `dylan` | SSH key only, groups `sudo` and `adm` (read logs); listed in `AllowUsers` |
| Server (services) | `lifelog`, `lifelog-backup` | system users without login; each reads only its own configuration |
| Atlas project `lifelog-test` | Dogan, Dylan | project owners |
| Atlas database users | `lifelog-server` (`readWrite`), `lifelog-backup` (`read`) | only database `lifelog_test`, only the `lifelog-test` cluster |
| App accounts | `admin1` (Dogan), `admin2` (Dylan) | admins |
| App accounts | `tester01` … `tester05` | the testers of Prof. Pree; never used by us |
| App accounts | `tester06` („Team-Test“) | our own test account; all our tests on the server use this one |

Giving someone SSH access (their public key only, never a private key):

```sh
sudo adduser --gecos "" NAME                       # start password for sudo, sent separately
sudo usermod -aG sudo,adm NAME
sudo install -d -m 700 -o NAME -g NAME /home/NAME/.ssh
echo 'ssh-ed25519 AAAA… NAME' | sudo tee /home/NAME/.ssh/authorized_keys
sudo chown NAME:NAME /home/NAME/.ssh/authorized_keys
sudo chmod 600 /home/NAME/.ssh/authorized_keys
sudo nano /etc/ssh/sshd_config.d/10-lifelog-hardening.conf   # add NAME to AllowUsers
sudo sshd -t && sudo systemctl reload ssh          # keep the current session open until NAME can log in
```

The person changes the start password with `passwd` right after the first
login. To check the server's identity on the first login, compare the
fingerprint SSH shows with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`
on the server.

## Everyday tasks

Logs (live, Ctrl-C to stop; HTTP requests from scanners answered 401 are normal):

```sh
sudo journalctl -u lifelog -n 50 -f
sudo journalctl -u caddy -n 50 --no-pager
```

Accounts (the wrapper needs `sudo`; passwords are shown once, straight into the password manager):

```sh
sudo lifelog-users list
sudo lifelog-users add-batch --prefix tester --count 5
sudo lifelog-users reset-password --username tester01
sudo lifelog-users disable --username tester01
```

Delete an account with all its data. Stop lifelog first and start it again
afterwards: an upload that is still running can store its entry minutes
later, and without the account nobody finds it again. The app does not work
in the meantime.

```sh
sudo systemctl stop lifelog
sudo lifelog-users delete --username tester05
sudo systemctl start lifelog
```

Change the configuration without showing secrets:

```sh
sudo nano /etc/lifelog/lifelog.env                 # paste secrets in the editor, never with echo
sudo awk -F= '{print $1, "=", length($0)-length($1)-1, "chars"}' /etc/lifelog/lifelog.env
sudo systemctl restart lifelog
```

Which Gemini models answer right now, with the server key. `awk` reads the
key, not a shell: `lifelog.env` is a file for systemd, and a shell would
lose a value with `&`. The key goes through a pipe, so neither the screen
nor `ps` shows it:

```sh
for m in gemini-3.8-flash gemini-3.6-flash gemini-3.1-flash-lite; do
  sudo awk '
    sub(/^[ \t]*GEMINI_API_KEY[ \t]*=[ \t]*/, "") {
      sub(/[ \t\r]+$/, "")
      q = substr($0, 1, 1)
      if ((q == "\"" || q == "\047") && q == substr($0, length($0))) $0 = substr($0, 2, length($0) - 2)
      key = $0
    }
    END {
      if (key == "") { print "GEMINI_API_KEY not found" > "/dev/stderr"; exit 1 }
      print "x-goog-api-key: " key
    }' /etc/lifelog/lifelog.env |
    curl -s -o /dev/null --max-time 60 -w "$m HTTP %{http_code} %{time_total}s\n" \
      -H @- -H "Content-Type: application/json" \
      -d '{"contents":[{"parts":[{"text":"Antworte nur mit OK."}]}]}' \
      "https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent"
done
```

## Deploying a new backend

First a backup, on the server. Go on only when the log says
„backup ok: … bytes“:

```sh
sudo systemctl start lifelog-backup.service
sudo journalctl -u lifelog-backup.service -n 10 --no-pager
```

Then build, from `backend/` on the branch to deploy. On the Mac:

```sh
mkdir -p /tmp/lifelog-build
for cmd in server users speechcheck; do
  GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" \
    -o /tmp/lifelog-build/lifelog-$cmd ./cmd/$cmd
done
shasum -a 256 /tmp/lifelog-build/*
scp /tmp/lifelog-build/lifelog-* lifelog:/tmp/        # Host "lifelog" in ~/.ssh/config
```

Or on Windows, in PowerShell:

```powershell
$build = Join-Path $env:TEMP "lifelog-build"
$env:GOOS = "linux"; $env:GOARCH = "amd64"; $env:CGO_ENABLED = "0"
foreach ($cmd in "server", "users", "speechcheck") {
  go build -trimpath -ldflags="-s -w" -o "$build\lifelog-$cmd" "./cmd/$cmd"
  if ($LASTEXITCODE) { throw "lifelog-$cmd was not built" }
}
Remove-Item Env:GOOS, Env:GOARCH, Env:CGO_ENABLED     # otherwise go run builds for Linux too
$files = Get-ChildItem "$build\lifelog-*"
$files | ForEach-Object { (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower() + "  " + $_.Name }
scp $files.FullName lifelog:/tmp/                     # Host "lifelog" in .ssh\config of the user folder
```

On the server:

```sh
sha256sum /tmp/lifelog-*                              # must match the checksums of the build
sudo cp -p /opt/lifelog/bin/lifelog-server /opt/lifelog/bin/lifelog-server.prev   # for a rollback
sudo install -o root -g root -m 755 /tmp/lifelog-server /tmp/lifelog-users /tmp/lifelog-speechcheck /opt/lifelog/bin/
rm /tmp/lifelog-*
sudo systemctl restart lifelog
curl -s http://127.0.0.1:8080/api/v1/status; echo
sudo journalctl -u lifelog -n 30 --no-pager
```

Rollback, if the new backend misbehaves, to a backend built from `main`
since 2026-12-23 11:20 (pull request #87):

```sh
sudo install -o root -g root -m 755 /opt/lifelog/bin/lifelog-server.prev /opt/lifelog/bin/lifelog-server
sudo systemctl restart lifelog
```

To an older one, end all sessions before it starts (everybody logs in
again):

```sh
sudo systemctl stop lifelog
sudo install -o root -g root -m 755 /opt/lifelog/bin/lifelog-server.prev /opt/lifelog/bin/lifelog-server
sudo lifelog-users revoke-sessions --all && sudo systemctl start lifelog
```

If ending the sessions fails, lifelog stays stopped; run the last line
again. The older backend does not know the password version
(`passwordVersion`, docs/GLOSSARY.md) and would accept a session that a
new password has ended but that is still stored. When the newer backend
comes back, do the same: stop, install, revoke, start, because the older
one stores sessions without a password version.

**Uploads in the background** (since the backend of plan item E,
docs/API.md 3.1): one worker in `lifelog-server` reads the uploads one
after another. A restart (deploy, `systemctl restart`, a crash) interrupts
the document it is reading; nothing is lost. After the restart that
document is read again from the start at the latest 7 minutes later (when
its lock ends); the other waiting documents go on at once. A document that
was interrupted 3 times becomes „Fehlgeschlagen“ (`INTERNAL_ERROR`) and can
be retried in the app. So restart when no large batch is running, if you
can. What the worker does:

```sh
sudo journalctl -u lifelog --no-pager | grep 'upload worker'   # entry ID, step, code, duration; never content
```

The daily limit for uploads is off by default (`LIMIT_UPLOADS_PER_DAY`
missing or `0`); a number in `/etc/lifelog/lifelog.env` switches it on.
The spend cap of the Gemini account and the monthly limit of the Anthropic
workspace (set, managed by Dogan) stay the protection of the budget.

Deploy backend and app together when the app needs new endpoints: first
the backend (the old app keeps working with it), then the new APK. Raise
the app version in `app/pubspec.yaml` before building, so that the
installed version can be told apart.

The app is built with the server address:

```sh
cd app && flutter build apk --release --dart-define=API_BASE_URL=https://lifelog-test.duckdns.org
```

### The second language of the OCR

Since 2026-12-30 the backend reads a scan or a photo three times
(docs/API.md, verification). For the second reading it should have
`deu_best`, the more accurate German model of Tesseract (tessdata_best
4.1.0, Apache-2.0, 8.6 MB). Without it the normal model reads all three
times. In the measurement that found 2 % fewer values, and a decimal comma
that both cleaned readings lost was not noticed (21,2 read as 212; 8 of
2100 invented values, none with `deu_best`:
[docs/ocr](ocr/README.md)). No package of Debian has it, so once per
server:

```sh
cd /tmp
curl -fL -o deu_best.traineddata \
  https://github.com/tesseract-ocr/tessdata_best/raw/4.1.0/deu.traineddata
echo "8407331d6aa0229dc927685c01a7938fc5a641d1a9524f74838cdac599f0d06e  deu_best.traineddata" | sha256sum -c -
                                                      # go on only after "OK"; 8,628,461 bytes
dir=$(dirname "$(dpkg -L tesseract-ocr-deu | grep '/deu.traineddata$')"); echo "$dir"
sudo install -o root -g root -m 644 deu_best.traineddata "$dir/"
rm deu_best.traineddata
tesseract --list-langs                                # must list deu and deu_best
```

Then `TESSERACT_SECOND_LANG=deu_best` in `/etc/lifelog/lifelog.env` and
restart. The log line „verification“ then names both,
`tesseract … deu` and `tesseract … deu_best`:

```sh
sudo systemctl restart lifelog
sudo journalctl -u lifelog -n 30 --no-pager | grep -i -E 'verification|TESSERACT'
```

If it says „TESSERACT_SECOND_LANG not installed“, the file is missing or
not in the folder of `deu.traineddata`. A backend from before 2026-12-30
ignores the variable.

### Checking the stored entries again (`ocrcheck`)

A deploy that changes OCR or the rules of the check does not check the
stored entries again; `ocrcheck` does. For example, a digital PDF checked
by a backend built from `main` before #47 (merged 2026-12-03, commit
`dce661a`) keeps `needsReview: true` until then (docs/API.md, verification,
`nameRowRule`). `ocrcheck` reads the originals with the same programs as an
upload (`pdftotext`, `tesseract`) and calls no model:

| Flags | What it does |
|---|---|
| none | shows what it would fill in for entries that were never checked |
| `-write` | fills them in |
| `-recheck` | shows what checking every entry again would change, and how many values were found in the original, how many of the others both models read the same, and how many are really open |
| `-recheck -write` | checks every entry again and stores the result |
| `-units` | as `-recheck`, and lists the units that were not found next to their value; stores nothing, refused with `-write` |

- **lifelog keeps running.** `ocrcheck` reads each entry right before its
  check and stores the words and the verification together, only if the
  entry did not change in the meantime. A correction or a delete during
  the check wins; the entry is skipped and counted. So is an entry that is
  being read again: it has no values to check until that is over.
- **Built from the commit that is deployed**, and only after that deploy.
  A backend built from `main` before #81 (merged 2026-12-22, commit
  `9f73268`) does not mark its corrections: while it runs, `ocrcheck -write`
  would not notice one and could store a check of the old values.
- It is not one of the installed programs. Build it like them (`ocrcheck`
  in the list of the loop), install it as `/opt/lifelog/bin/lifelog-ocrcheck`
  and run it with the configuration like `lifelog-users`. It needs all of
  `lifelog.env`, not only the database.
- First without `-write`, then a backup, then with `-write`.
- A run ends after one hour with an error (a scan or photo is read three
  times). What it stored until then
  stays. `-write` alone goes on with the rest the next time; `-recheck`
  starts again with the first entry.
- Better not while many documents are being uploaded: the OCR of an upload
  has 30 seconds, in the background 2 minutes, and both share the
  processor. `ocrcheck` itself gives every document 2 minutes.
- The output has only entry IDs, types and counts, no file names or
  values; the list of `-units` has only units and what looks like one.
  Without a `demo` folder, as on the server, it skips its measurement. Exit
  code 1 with „original missing, not checked“ names entries that have lost
  their original.

## Original files on disk (planned, not yet switched on)

Since PR `files-on-disk` the backend can keep the originals in
`/var/lib/lifelog/files` instead of GridFS (Atlas M0 has 0.5 GB; on
2026-12-02 the originals were 90 % of the data, about 3 MB per entry).
Every file is encrypted with AES-256-GCM (`backend/internal/store/diskfiles.go`).
Without `FILES_DIR` nothing changes.

Switching on (with a deploy, after a backup):

0. Before: a new consent version (the originals are then stored at
   netcup, not at MongoDB Atlas; testers confirm again), and enough disk:
   `df -h /var/lib` (about 3 MB per photo entry).
1. Key: `openssl rand -base64 32` **on the Mac**, store it in the password
   manager („Lifelog Dateischlüssel (FILES_KEY)“) **before** using it.
   Without the key no file and no backup of a file can be read.
2. `sudo systemctl edit lifelog.service`:
   ```
   [Service]
   StateDirectory=lifelog
   StateDirectoryMode=0750
   ```
   systemd creates `/var/lib/lifelog` for the user `lifelog`; with
   `ProtectSystem=strict` it is the only place besides the backups the
   service may write.
3. `lifelog.env`: `FILES_DIR=/var/lib/lifelog/files` and `FILES_KEY=…`
   (in the editor, never with echo). Then restart; the log says
   „original files on disk, encrypted“.
4. Move the old files **with the server stopped**
   (`sudo systemctl stop lifelog`; a delete during the move could leave a
   copy on disk): `go run ./cmd/files` (copy and check), then
   `go run ./cmd/files -remove` (frees Atlas), then start the server. Built like the other
   programs as `/opt/lifelog/bin/lifelog-files`, run with the configuration
   like `lifelog-users`.
5. Backup: `sudo usermod -aG lifelog lifelog-backup` (files are 640,
   folders 750, group `lifelog`), and in `/usr/local/bin/lifelog-backup`
   after the `mongodump` step a second archive of the folder, encrypted
   with the same `age` key:
   `tar -C /var/lib/lifelog -cf - files | age -R /etc/lifelog-backup/recipient.txt > ….files.tar.age.part`,
   then rename like the database archive. The backup service needs
   `ReadOnlyPaths=/var/lib/lifelog`. Restore test: both archives.

## Backup and restore

Since 2026-11-27. Every night at about 03:15 (`RandomizedDelaySec=10min`,
`Persistent=true`: a run missed while the server was off is made up),
`lifelog-backup.service` runs `/usr/local/bin/lifelog-backup` as the system
user `lifelog-backup`, sandboxed like the backend
(`ProtectSystem=strict`, it may only write `/var/backups/lifelog`):

```
Atlas ──mongodump (Atlas user lifelog-backup, read only)──▶ gzip archive
      ──age (public key)──▶ /var/backups/lifelog/lifelog-YYYYMMDD-HHMMSS.archive.gz.age
```

- The whole database `lifelog_test`: entries, chunks, OCR words,
  originals (GridFS), users (bcrypt hashes), sessions (SHA-256 of the
  tokens), usage counters, audit log, and the routines once deployed. No
  password or token in it can be used as it is.
- The archive is encrypted while it is written; no unencrypted copy is
  ever on the disk. The file is written as `….part` and renamed only when
  everything succeeded, so an interrupted backup never looks complete.
- `set -o pipefail`: a failing `mongodump` fails the whole run.
- Backups older than 14 days are deleted, but only after a successful run;
  a series of failures never deletes the good backups.
- The password of `lifelog-backup` is in a config file
  (`mongodump --config`), not on the command line, where `ps` would show it.
- **The private `age` key is not on the server.** It is in Dogan's password
  manager (entry „Lifelog Backup-Schlüssel (age)“) and on his Mac in
  `~/.lifelog-backup/key.txt`. Without it no backup can be restored.
- **Not covered:** the backups are on the same server. They protect against
  data loss in Atlas and against deleting by mistake, not against losing
  the server. A second location is still open.
- **Not in the backup:** the Atlas Vector Search index. The backend creates
  it on start from `backend/internal/store/chunks_vector.json`; until it is
  `READY`, questions answer `503`.

Check the last runs:

```sh
systemctl list-timers lifelog-backup.timer --no-pager
sudo journalctl -u lifelog-backup.service --since "-2 days" --no-pager    # "backup ok: … bytes"
sudo ls -la /var/backups/lifelog/
```

Run a backup now (e.g. before a deploy):

```sh
sudo systemctl start lifelog-backup.service
```

### Restore test (monthly, and after changes to the data model)

Only proves that a backup is complete; it never touches Atlas. Rehearsed on
2026-11-27: 43 of 43 documents and all indexes restored. On the Mac, with
`mongodb-community` and `mongodb-database-tools` from the tap `mongodb/brew`
(`brew trust --formula …` for each) and `age`:

```sh
# server: a copy the own user can read
sudo install -m 600 -o "$USER" -g "$USER" /var/backups/lifelog/FILE.age ~/
# Mac
scp lifelog:FILE.age ~/.lifelog-backup/ && ssh lifelog rm FILE.age
mkdir -p /tmp/lifelog-restoretest
mongod --dbpath /tmp/lifelog-restoretest --bind_ip 127.0.0.1 --port 27017   # own terminal
age -d -i ~/.lifelog-backup/key.txt ~/.lifelog-backup/FILE.age \
  | mongorestore --uri mongodb://127.0.0.1:27017 --archive --gzip \
      --nsFrom 'lifelog_test.*' --nsTo 'restoretest.*'
# compare "N document(s) restored successfully. 0 … failed" with the counts of the backup
# then: Ctrl-C in the mongod terminal
rm -rf /tmp/lifelog-restoretest ~/.lifelog-backup/FILE.age
```

### Restoring into Atlas (emergency)

**Overwrites the database with the state of the backup; everything since
then is lost.** Not rehearsed against Atlas yet. Needs the private key on
the server for the duration of the restore, and the `readWrite` user of the
backend.

```sh
# Mac: the private key into the own home on the server (600), never into the repo
ssh lifelog 'umask 077; cat > ~/age-key.txt' < ~/.lifelog-backup/key.txt
# server
sudo systemctl stop lifelog
sudo systemctl start lifelog-backup.service       # a backup of the current state first
# the URI for mongorestore, read with awk: a shell would lose the value because of its "&"
sudo awk '
  sub(/^[ \t]*MONGODB_URI[ \t]*=[ \t]*/, "") {
    sub(/[ \t\r]+$/, "")
    q = substr($0, 1, 1)
    if ((q == "\"" || q == "\047") && q == substr($0, length($0))) $0 = substr($0, 2, length($0) - 2)
    uri = $0
  }
  END {
    if (uri == "") { print "MONGODB_URI not found" > "/dev/stderr"; exit 1 }
    gsub("\047", "\047\047", uri)
    print "uri: \047" uri "\047"
  }' /etc/lifelog/lifelog.env | sudo sh -c 'umask 077; cat > /root/restore.yaml'
sudo grep -c "^uri: 'mongodb" /root/restore.yaml  # must print 1; does not show the URI
sudo bash -c 'age -d -i ~'"$USER"'/age-key.txt /var/backups/lifelog/FILE.age \
  | mongorestore --config=/root/restore.yaml --archive --gzip --drop --nsInclude "lifelog_test.*"'
sudo rm /root/restore.yaml; rm ~/age-key.txt
sudo systemctl start lifelog
sudo journalctl -u lifelog -n 30 --no-pager       # vector index created / updating
```

## Repository rules

Since 2026-11-28 a ruleset protects `main` on GitHub: no direct pushes, no
force pushes, no deleting; changes only through a pull request, and only
when both CI checks (`Backend (Go)`, `App (Flutter)`, from
`.github/workflows/ci.yml`) are green. Required approvals: 0 for now. Nobody
is on the bypass list, also not the owner.

## Security check before testers get access

- [ ] `ssh root@…` and `ssh -o PubkeyAuthentication=no …` are refused
- [ ] `sudo ufw status verbose`: only 22 (LIMIT), 80, 443
- [ ] `ss -tlnp`: 8080 only on 127.0.0.1, nothing else open to the outside
- [ ] `sudo ls -l /etc/lifelog/lifelog.env`: `-rw------- root root`
- [ ] `curl -sI https://lifelog-test.duckdns.org/api/v1/status`: HSTS, no `Server` header
- [ ] Every endpoint except `/status` and `/auth/login` answers 401 without a token
- [ ] Two accounts: neither sees, opens, changes or deletes the other's entries (IDOR, 404)
- [ ] Login lock after repeated wrong passwords works behind Caddy
- [ ] The log contains no texts, transcripts, tokens or keys
- [ ] Atlas: network access only the server address; user only `readWrite` on `lifelog_test`
- [ ] Gemini key: only the Gemini API, only the server addresses; spend cap set
- [ ] Anthropic key: only in `/etc/lifelog/lifelog.env`; monthly limit of the workspace set; after a start the log says `second reading model` with model and consent version (`sudo journalctl -u lifelog -n 50 --no-pager | grep 'second reading model'`)
- [ ] `curl -sI http://lifelog-test.duckdns.org`: 308 to HTTPS, no `Server` header
- [ ] `systemctl list-timers lifelog-backup.timer`: next run set; last run „backup ok“
- [ ] `sudo ls -l /etc/lifelog-backup/`: `mongodump.yaml` 640 root:lifelog-backup; no private key on the server
- [ ] Atlas: `lifelog-backup` only `read` on `lifelog_test`
