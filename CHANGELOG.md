# Changelog

All notable changes to this project are recorded here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Film and series library with Jellyfin, with one account per person.
- Updates of applications with two-part versions, with a verified copy of their configuration folder.

## [1.1.0] - 2026-12-26

### Added

- Disk health checks with `smart-scan`, temperature and memory monitoring with `telescreen`.
- Alerts when network filtering is inactive or when update checks fail three times in a row.
- `cloud-maison-etat` shows the deployed version.
- Backup, restore, deployment and rollback procedures.
- Automatic checks on every pull request, including a full installation on a clean Debian, and automated releases.

### Changed

- Ports published by Docker are restricted to the local network.
- Containers run with `no-new-privileges`, and their logs are limited to 30 MB each.
- `installer.sh` installs the tools from `homelab` and retries failed downloads.

## [1.0.0] - 2026-12-23

### Added

- Repeatable installation of a Debian server.
- Private photo library with Immich.
- Monitoring and Telegram alerts.
- Maintenance account limited to two commands.

[Unreleased]: https://github.com/iamjuli3n-cmd/cloud-maison/compare/v1.1.0...master
[1.1.0]: https://github.com/iamjuli3n-cmd/cloud-maison/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/iamjuli3n-cmd/cloud-maison/releases/tag/v1.0.0
