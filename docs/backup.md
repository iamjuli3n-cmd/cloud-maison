# Backup and restore

A manual copy of the server's data to an external disk, and how to restore it. Immich keeps running during
the copy.

> **The copy contains passwords and private photos in clear text.** Keep the disk in a safe place, unplugged.

## What is copied

| Folder on the disk | Content |
|---|---|
| `database/` | Accounts, albums and photo information, one file per copy |
| `photos/` | Photos, videos and thumbnails |
| `settings/` | Immich version and password (`immich.env`), Telegram settings (`notif.env`) |

Films, series and Jellyfin accounts are not included.

The database is copied before the photos. A photo added in between is then only missing from the database
copy, instead of being listed without its file. Never copy `/srv/immich/postgres` while Immich is running:
the result may be unusable.

## Make a copy

Use an external disk formatted as exFAT, NTFS or ext4, with more free space than `/srv` uses.

1. Plug in the disk and find its partition, for example `/dev/sdb1`. Check its size and name:

   ```bash
   lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
   ```

2. Open an administrator session, then mount the disk. **Replace `/dev/sdX1` with the partition found above.**

   ```bash
   sudo -i
   ```

   ```bash
   apt-get install -y rsync
   mkdir -p /mnt/backup
   mount /dev/sdX1 /mnt/backup
   mountpoint /mnt/backup
   ```

   Continue only if the last line says that `/mnt/backup` is a mountpoint. Otherwise, the copy would go to the
   server's own disk.

3. Copy the database, the photos, then the settings:

   ```bash
   copy=/mnt/backup/cloud-maison
   mkdir -p $copy/database $copy/photos $copy/settings
   docker exec immich_postgres sh -c 'pg_dump --clean --if-exists -U "$POSTGRES_USER" "$POSTGRES_DB"' | gzip > $copy/database/immich-$(date +%Y%m%d-%H%M%S).sql.gz
   rsync -rt --modify-window=2 --info=progress2 /srv/photos/ $copy/photos/
   cp /opt/cloud-maison/apps/immich/.env $copy/settings/immich.env
   cp /etc/cloud-maison/notif.env $copy/settings/notif.env
   ```

   The next copies only transfer new photos. Photos deleted from Immich stay on the disk.

4. Verify the copy:

   ```bash
   sync
   zcat "$(ls -t $copy/database/*.sql.gz | head -1)" | tail -20 | grep 'dump complete'
   rsync -rcn --out-format='DIFFERENT: %n' /srv/photos/ $copy/photos/
   ls -l $copy/settings
   ```

   The first check must print `PostgreSQL database dump complete`. The second reads every photo again and must
   print nothing: if it lists files, run step 3 again. A photo added since the copy may be listed.

5. Unmount the disk before unplugging it:

   ```bash
   cd /
   umount /mnt/backup
   exit
   ```

## Restore

This replaces the Immich database of the server. Use it on a new installation, not on a server that contains
photos missing from the copy.

1. Install the server as described in the [README](../README.md#getting-started). Do not create an account in Immich.
2. Mount the disk as described in step 2 above.
3. Stop Immich, set aside the empty database, and use the same Immich version as the copy:

   ```bash
   copy=/mnt/backup/cloud-maison
   cd /opt/cloud-maison/apps/immich
   docker compose down
   mv /srv/immich/postgres /srv/immich/postgres-before-restore
   sed -i "s/^IMMICH_VERSION=.*/$(grep '^IMMICH_VERSION=' $copy/settings/immich.env)/" .env
   grep '^IMMICH_VERSION=' .env
   ```

   The new installation keeps its own database password: the old one is not needed.

4. Restore the photos, then the latest database copy:

   ```bash
   rsync -rt --modify-window=2 --info=progress2 $copy/photos/ /srv/photos/
   docker compose up -d --wait database
   zcat "$(ls -t $copy/database/*.sql.gz | head -1)" \
     | sed "s/SELECT pg_catalog.set_config('search_path', '', false);/SELECT pg_catalog.set_config('search_path', 'public, pg_catalog', true);/g" \
     | docker exec -i immich_postgres sh -c 'psql -q -U "$POSTGRES_USER" -d "$POSTGRES_DB" --single-transaction --set ON_ERROR_STOP=on' > /dev/null \
     && docker compose up -d
   ```

   If the database cannot be restored, Immich is not started and the error is displayed.

5. Restore the Telegram settings:

   ```bash
   install -m 600 $copy/settings/notif.env /etc/cloud-maison/notif.env
   ```

6. Sign in to Immich with an account from the copy, then open an album, a photo and a video.
7. Unmount the disk. When everything has been checked, `/srv/immich/postgres-before-restore` can be deleted.

## Undo an update

`cloud-maison-maj` keeps a copy in `/srv/sauvegardes` before each update.

For an application saved as a folder (`.tar.gz`), such as Jellyfin, replace the three values at the top. Anything that
changed since the update is lost.

```bash
sudo -i
```

```bash
app=jellyfin
version=12.3
archive=/srv/sauvegardes/jellyfin-12.3-DATE.tar.gz

cd /opt/cloud-maison/apps/$app
. ./app.conf
docker compose down
mv "$DOSSIER_CONFIG" "$DOSSIER_CONFIG-before-restore"
tar -C "$(dirname "$DOSSIER_CONFIG")" -xpzf "$archive"
sed -i "s/^$VARIABLE_VERSION=.*/$VARIABLE_VERSION=$version/" .env
docker compose up -d
```

When everything has been checked, the `-before-restore` folder can be deleted.

For Immich (`.sql.gz`), follow steps 3 and 4 of the restore above, with this file and the previous version. The photos do
not need to be copied.

See also the [Immich documentation](https://docs.immich.app/administration/backup-and-restore).
