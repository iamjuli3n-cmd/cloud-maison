# Releases and deployment

The server only runs versions that were reviewed and tested. GitHub never connects to it: the administrator
starts every deployment.

## From a ticket to the server

1. Create a branch for the ticket, then open a pull request.
2. GitHub checks the scripts, the configuration and leaked secrets, and installs everything on a clean Debian when the
   installation changes. A pull request with a failed check cannot be merged.
3. Merge the pull request. Its branch is deleted automatically.
4. Publish a release, then deploy it.

## Publish a release

1. In a pull request, describe the version in `CHANGELOG.md`, under `## [X.Y.Z] - YYYY-MM-DD`.
2. Once it is merged, create the tag on `master`:

   ```bash
   git switch master
   git pull
   git tag -a vX.Y.Z -m "vX.Y.Z"
   git push origin vX.Y.Z
   ```

GitHub runs every check again, then publishes the release with the text of the changelog. If a check fails, nothing is
published.

## Deploy

On the server, in the folder of this repository:

```bash
git fetch --tags
git switch --detach vX.Y.Z
sudo ./installer.sh path/to/key.pub
sudo cloud-maison-etat
```

The state must show the new version and no failed service. Existing data, secrets and application versions are kept.
The latest release of the `homelab` tools is installed at the same time.

## Roll back

Deploy the previous version in the same way. This restores the commands, the scheduled tasks and the Compose files.

It does **not** undo:

- **Application versions.** Immich keeps its installed version. Its database may have been migrated and cannot go back:
  use the copy made by `cloud-maison-maj` in `/srv/sauvegardes`, or a [full backup](backup.md).
- **Files added by the newer version.** A new scheduled task keeps running until it is disabled:
  `sudo systemctl disable --now NAME`.
- **Debian, Docker and `homelab` updates.**
