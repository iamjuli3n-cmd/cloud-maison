# cloud-maison

**A self-hosted home cloud on a recycled PC.** Photos from the family's phones, health monitoring and
Telegram alerts, all kept on the local network.

![Debian](https://img.shields.io/badge/Debian-13-A81D33?logo=debian&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Bash](https://img.shields.io/badge/Bash-scripts-4EAA25?logo=gnubash&logoColor=white)

One script turns a fresh Debian installation into a working server.

## Features

- **Private photo library**: [Immich](https://immich.app) receives photos and videos from each phone, with one account per person.
- **Film and series library**: [Jellyfin](https://jellyfin.org) plays them on every device at home. It can read the library, never change it.
- **Monitoring**: disk space, network filtering and applications are checked every 10 minutes, with one alert on failure and one on recovery.
- **Disk health**: [`smart-scan`](https://github.com/iamjuli3n-cmd/homelab#smart-scan) looks for signs of failure every day and sends a weekly summary.
- **Overheating**: [`telescreen`](https://github.com/iamjuli3n-cmd/homelab#telescreen) watches the temperatures and the memory all day.
- **Telegram alerts**: sent by [`notif`](https://github.com/iamjuli3n-cmd/homelab), a command-line tool written in Rust.
- **Controlled updates**: Debian security fixes install themselves. Application updates are announced, then applied on demand after a database backup.
- **Least privilege**: a restricted maintenance account can check the server and run minor updates, but cannot read photos or secrets.

## How it works

```mermaid
flowchart LR
    phones[Phones] -->|local network| immich
    subgraph server[Debian server]
        immich[Immich<br/>Docker Compose] --> data[(Photos<br/>/srv)]
        timers[systemd timers] --> checks[Health and update checks]
        checks --> immich
        checks --> notif[notif<br/>Rust]
    end
    notif --> telegram[Telegram]
```

See [Architecture](docs/architecture.md) for the design decisions.

## Getting started

Requirements: Debian 13 on an x86-64 machine, a user with `sudo`, and an SSH public key for the
maintenance account.

```bash
sudo apt install git
git clone https://github.com/iamjuli3n-cmd/cloud-maison.git
cd cloud-maison
sudo ./installer.sh path/to/key.pub
```

Immich is then available at `http://<server>:2283` and Jellyfin at `http://<server>:8096`. Open both right away and
create the administrator account: until then, anyone on the local network could do it. [Jellyfin](docs/jellyfin.md)
explains how to add the libraries and one account per person. The script can be run again safely: it keeps
existing data, secrets and installed versions.

To receive alerts, create `/etc/cloud-maison/notif.env` from
[`config/notif.env.example`](config/notif.env.example). Without it, the disks and the temperatures
are not checked. Run `installer.sh` again afterwards.

## Commands

| Command | Purpose |
|---|---|
| `sudo cloud-maison-etat` | Show the state of the server |
| `sudo cloud-maison-maj immich v4.0.2` | Update an application |
| `sudo cloud-maison-alerte info "Title" "Message"` | Send an alert |

## Development

`check.sh` checks the scripts, the configuration and the image versions, then runs the tests. GitHub runs it on
every pull request, along with a search for leaked secrets. To run it before each push as well:

```bash
sudo apt install shellcheck bats jq
git config core.hooksPath .githooks
```

It also needs `docker compose`, but Docker does not have to be running. On Windows, install the tools in WSL: the
hook runs there.

When the installation changes, GitHub also installs everything twice on a disposable Debian 13, then checks the
applications, the rights of the maintenance account and the network filtering. To run it elsewhere, with Docker:
`tests/install/run.sh`.

## Project layout

| Path | Content |
|---|---|
| `installer.sh` | Installs or repairs the server |
| `apps/` | One Docker Compose folder per application |
| `bin/` | Maintenance commands |
| `systemd/` | Scheduled checks |
| `config/` | System configuration and example settings |
| `tests/` | Automated tests, run by `check.sh` |
| `docs/` | Architecture, [deployment](docs/deployment.md), [backup](docs/backup.md), [Jellyfin](docs/jellyfin.md) and [roadmap](docs/roadmap.md) |
