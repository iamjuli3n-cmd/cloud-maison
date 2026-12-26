# Jellyfin

How to set up Jellyfin after its installation, and how to give each person their own account. The names below are
examples. Labels are those of the French interface.

## First start

Open `http://<server>:8096` right after the installation: until the administrator account exists, anyone on the local
network could create it.

1. Choose the language, then a name and a strong password for the administrator.
2. Add the libraries: **Films** with the folder `/media/films`, **Séries** with `/media/series`.
3. If remote access or automatic port mapping is offered, leave both disabled.

The administrator account is for administration only. Create a standard account for yourself as well, and use it on the TV
and phones.

## Add a person

1. Sign in as the administrator, then open **Tableau de bord** > **Utilisateurs** > **+**.
2. Enter a name, for example `alice`, and a password. Give access to the **Films** and **Séries** libraries.
3. Open the new account and check that these permissions are **not** ticked:
   - manage the server;
   - delete media, for any library;
   - edit subtitles, and manage collections or lyrics.
4. Keep media playback ticked, including the options that allow conversion: some devices need it.

Then sign in with that account: the **Tableau de bord** entry must not appear in the menu.

## What a standard account can do

| Action | Standard account | Administrator |
|---|---|---|
| Watch films and series | Yes | Yes |
| Own history, favorites and progress | Yes | Yes |
| Change titles, pictures or descriptions | No | Yes |
| Open the dashboard, manage accounts | No | Yes |
| Delete a file | No | No: Jellyfin can only read the library |

## Wrong film or picture

Jellyfin recognizes a film by its file name, not by its content. Name it `Title (Year)/Title (Year).mkv`, or correct it
with **Identifier** in the menu of the film, as the administrator.
