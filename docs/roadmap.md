# Roadmap

## Version 1

- [x] Debian server with a repeatable installation
- [x] Photo and video uploads from phones with Immich
- [x] Monitoring and Telegram alerts
- [ ] Check that each account only sees its own photos
- [ ] Read-only network folder, so each person can copy their photos to an external drive
- [ ] "New additions" page: a very simple view of your own photos, with those added since your last visit first

## Version 2: Jellyfin

A shared library of films and series, watchable on the TV.

- [ ] Jellyfin with one account per person, read-only for the household
- [ ] TV app connected to the server
- [ ] Simple page to request a title
- [ ] Download component: a separate service, maintained outside this repository, that places finished files in an import folder
- [ ] Import: move finished files from that folder into the library
- [ ] Automatic cleanup: remove titles after one month unless marked as "keep"
- [ ] Storage limit, to protect the space reserved for photos

## Version 3: smart photo tags

- [ ] Small custom machine learning model, running locally on the GTX 1050
- [ ] Tag new photos in Immich as they arrive, without modifying the files

## Ideas

- **Telegram commands**: ask for the server's state from a phone, read-only
- **Rust tools** from [homelab](https://github.com/iamjuli3n-cmd/homelab): media renamer, duplicate finder
