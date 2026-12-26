# Architecture

## Principles

- **Applications run in Docker Compose**, isolated from each other.
- **Data lives in `/srv`**, outside the containers: removing a container deletes no data.
- **Monitoring runs directly on Debian** through systemd, so it still works when Docker does not.
- **Everything stays on the local network.**

## Decisions

| Topic | Choice | Reason |
|---|---|---|
| Photos | Official Immich server | Designed for phone uploads |
| Films and series | Official Jellyfin server | Free, without an account outside the server |
| Image recognition | Off by default | Saves memory on an 8 GB machine; enabled with `COMPOSE_PROFILES=ia` |
| Accounts | One per person | Private libraries; the administrator keeps technical access to the files |
| Deployment | Bash and Docker Compose | Simple enough for a single machine |
| Versions | Pinned | No unexpected application upgrade |
| Tools from `homelab` | Latest release, installed when `installer.sh` runs | Nothing is compiled on the server, and nothing changes until the administrator decides |
| Published ports | Local network only, filtered in the `DOCKER-USER` chain | Docker publishes ports without going through `ufw` |
| Jellyfin | Own unprivileged user, read-only library, 2 GB of memory at most | A problem in Jellyfin affects neither the photos nor Immich |
| Containers | `no-new-privileges`, logs limited to 30 MB each | Fewer rights, and no disk filled by logs |
| Disk encryption | None | The server restarts without a password |

## Accounts

| Account | Used for | Rights |
|---|---|---|
| Administrator | Managing the server | Full access through `sudo`, with a password |
| `agent` | Remote maintenance with an SSH key | `cloud-maison-etat` and minor updates with `cloud-maison-maj` |

`agent` cannot read photos, backups or secrets. Neither account belongs to the `docker` group, which
would be equivalent to administrator access.

## Films and series

| Folder | Content | Access from Jellyfin |
|---|---|---|
| `/srv/media/library/films` | Films | Read-only |
| `/srv/media/library/series` | Series | Read-only |
| `/srv/media/import` | Files waiting to be imported | None |
| `/srv/jellyfin` | Accounts, settings and cache | Read and write |

Name films `Title (Year)/Title (Year).mkv` and episodes `Title (Year)/Season 01/Title S01E01.mkv`. In Jellyfin, the
libraries are `/media/films` and `/media/series`.

## Scheduled tasks

| Task | When | Role |
|---|---|---|
| `cloud-maison-sante` | Every 10 minutes | Check disk space, network filtering and applications |
| `cloud-maison-veille` | Every morning | Announce new versions and security advisories, without installing them; alert after three failed checks in a row |
| `cloud-maison-disques` | Every morning | Alert when a disk shows signs of failure, with [`smart-scan`](https://github.com/iamjuli3n-cmd/homelab#smart-scan) |
| `cloud-maison-disques-recap` | Every Sunday | Send a summary of the disks, even when all is well |
| `cloud-maison-telescreen` | All day | Watch temperatures and memory, with [`telescreen`](https://github.com/iamjuli3n-cmd/homelab#telescreen). Alerts only: the automatic shutdown is not enabled yet |
| `cloud-maison-demarrage` | At startup | Report that the server has started |
| Debian security fixes | Daily | Install automatically, with a restart at 5 a.m. only if required |

## Network filtering

`installer.sh` records the local network in `/etc/cloud-maison/reseau`. `cloud-maison-parefeu` applies it
before Docker starts, whichever network card is used. Run `installer.sh` again if the network range changes.

If an application becomes unreachable, remove the filtering until the next Docker restart with
`sudo iptables -D DOCKER-USER -j CLOUD-MAISON`.

## Updating an application

1. Read the release notes.
2. Run `sudo cloud-maison-maj immich v4.0.2`. It downloads the version, backs up the database, restarts
   the application and checks that it responds.
3. Update the version in `apps/immich/.env.example`.

Before the update, an application with a PostgreSQL database is backed up while it runs. An application that keeps its
data in a folder, such as Jellyfin, is stopped first; if the backup fails, the previous version starts again. The last
five backups are kept in `/srv/sauvegardes`, readable by root only: they contain accounts and access tokens.
[Backup and restore](backup.md#undo-an-update) explains how to use them.

Each application describes its versions and its backup in `app.conf`.

Major versions may require changes to `compose.yml`. The administrator must confirm them with `--majeure`.

## Backup and recovery

This repository rebuilds the system, not its data. [Backup and restore](backup.md) explains how to copy the
photos, the database and the settings to an external disk, then restore them.

There is no automatic backup of photos. When reinstalling Debian on the same disk, do not format the
`/srv` partition.
