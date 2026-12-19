# Sravanam database backup and restore rehearsal

Nightly encrypted `pg_dump` of the production Postgres (`sravanam-db-1`), with a
throwaway-container restore rehearsal and systemd timer. Everything here is
stdlib-only run under `python3` (no venv needed).

Files:

- `backup_db.py` — dump → sanity check (`pg_restore --list`) → gpg encrypt →
  atomic publish → rotate to newest 14 → optional off-host `rsync`.
- `restore_rehearsal.py` — decrypt a backup, restore into a throwaway
  `postgres:16-alpine` container, print every table's row count, check `users`
  and `items` exist and are non-empty, remove the container.
- `systemd/sravanam-backup.service`, `systemd/sravanam-backup.timer`,
  `systemd/sravanam-backup.env.example`.

## Install on abhi (human steps)

1. Make sure a gpg public key for the backup recipient is in Bunny's keyring:

   ```sh
   gpg --list-keys <recipient>
   ```

2. Create the backup directory, owned by Bunny, mode 700:

   ```sh
   mkdir -p /home/Bunny/backups/sravanam
   chmod 700 /home/Bunny/backups/sravanam
   ```

3. Install the environment file (mode 600) and set the real recipient:

   ```sh
   install -m 600 \
     /home/Bunny/Hermes/via/apps/sravanam/ops/systemd/sravanam-backup.env.example \
     /home/Bunny/.config/sravanam-backup.env
   $EDITOR /home/Bunny/.config/sravanam-backup.env   # set SRAVANAM_BACKUP_GPG_RECIPIENT
   ```

   Optionally set `SRAVANAM_BACKUP_RSYNC_DEST` for an off-host copy.

4. Install and enable the timer:

   ```sh
   sudo cp /home/Bunny/Hermes/via/apps/sravanam/ops/systemd/sravanam-backup.{service,timer} /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now sravanam-backup.timer
   ```

5. Run one backup by hand and check its output:

   ```sh
   sudo systemctl start sravanam-backup.service
   journalctl -u sravanam-backup.service -n 50 --no-pager
   ls -l /home/Bunny/backups/sravanam
   ```

   To run the script directly instead (as Bunny):

   ```sh
   set -a; . /home/Bunny/.config/sravanam-backup.env; set +a
   python3 /home/Bunny/Hermes/via/apps/sravanam/ops/backup_db.py
   ```

## Verify the timer

```sh
systemctl status sravanam-backup.timer
systemctl list-timers sravanam-backup.timer
systemctl status sravanam-backup.service
journalctl -u sravanam-backup.service -n 50 --no-pager
```

The timer fires daily at 04:00 (`Persistent=true`, up to 300 s random delay).
A non-zero exit from `backup_db.py` shows as a failed `sravanam-backup.service`
run; the last successful log line starts with `ok:`.

## Restore rehearsal (safe, never touches production)

Run this whenever you want proof a backup is usable. It only talks to a
uniquely named throwaway container (random password, no published port, no
network) and removes it afterwards.

```sh
cd /home/Bunny/Hermes/via/apps/sravanam
set -a; . /home/Bunny/.config/sravanam-backup.env; set +a
python3 ops/restore_rehearsal.py                      # newest backup
python3 ops/restore_rehearsal.py /home/Bunny/backups/sravanam/sravanam-YYYYmmdd-HHMMSS.dump.gpg
```

It prints a row count for every table and exits 0 only when `users` and
`items` exist and are non-empty.

## Where the keys live

- **abhi (production)** holds ONLY the public key: `gpg --import sravanam-backup.pub.asc`.
  The private key is never copied to abhi, so a compromise of abhi cannot read old backups.
- The private key lives on **bharat** (and an offline copy), and `restore_rehearsal.py` runs
  on bharat against the off-host copy (`SRAVANAM_BACKUP_RSYNC_DEST` target), e.g.:

  ```sh
  SRAVANAM_BACKUP_DIR=/home/Bunny/backups/sravanam-offsite python3 ops/restore_rehearsal.py
  ```

- Rehearse a restore monthly; the result line to look for is `ok: restore rehearsal passed`.

## Real restore into production

Pick the backup to restore, decrypt it to a private temp file, stop the API,
restore into the live `sravanam` database, then start the API again.

```sh
BACKUP=/home/Bunny/backups/sravanam/sravanam-YYYYmmdd-HHMMSS.dump.gpg
umask 077
gpg --batch --yes --decrypt --output /tmp/sravanam-restore.dump "$BACKUP"

cd /home/Bunny/Hermes/via/apps/sravanam
docker compose stop api

docker exec -i sravanam-db-1 pg_restore \
  -U sravanam -d sravanam --clean --if-exists --no-owner --no-privileges \
  < /tmp/sravanam-restore.dump

docker compose start api
curl -fsS http://127.0.0.1:8110/health

rm -f /tmp/sravanam-restore.dump
```

Notes:

- `--clean --if-exists` drops the objects present in the dump before recreating
  them. Run a restore rehearsal on the same file first.
- Keep the plaintext `/tmp/sravanam-restore.dump` only for the duration of the
  restore and delete it immediately afterwards.
- Verify the API is healthy (`/health`) and spot-check the app before closing
  the incident.
