#!/bin/bash
# Met à jour un vrai Jellyfin avec cloud-maison-maj, puis restaure l'archive : le compte et le film déjà vu
# doivent revenir. À lancer en administrateur, sur un serveur de test uniquement.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"

app=jellyfin-essai
dossier=/opt/cloud-maison/apps/$app
donnees=/srv/$app
url=http://127.0.0.1:18096
avant=12.3 apres=12.4

rate() { echo "ECHEC $*" >&2; exit 1; }
trap 'cd /; docker compose --project-directory "$dossier" down >/dev/null 2>&1 || true; rm -rf "$dossier" "$donnees" "$donnees"-*' EXIT

prete() {
  for _ in $(seq 60); do
    [[ $(curl -fs --max-time 5 "$url/health") == Healthy ]] && return
    sleep 2
  done
  rate "Jellyfin ne répond pas"
}
jeton=""
api() {
  local methode=$1 chemin=$2
  shift 2
  curl -fsS --max-time 30 -X "$methode" -H 'Content-Type: application/json' \
    -H "Authorization: MediaBrowser Client=\"test\", Device=\"test\", DeviceId=\"test\", Version=\"1\"${jeton:+, Token=\"$jeton\"}" \
    "$@" "$url$chemin"
}
connexion() {
  local reponse
  jeton=""
  reponse=$(api POST /Users/AuthenticateByName -d '{"Username":"essai","Pw":"essai-jetable"}') || return
  jeton=$(jq -r .AccessToken <<<"$reponse")
}
films() { api GET '/Items?recursive=true&includeItemTypes=Movie&enableUserData=true'; }
verifier() {
  [[ $(api GET /System/Info/Public | jq -r .Version) == "$1"* ]] || rate "version $1 attendue"
  connexion || rate "le compte a disparu"
  [[ $(films | jq -r '.Items[0].UserData.Played') == true ]] || rate "le film déjà vu a été oublié"
}

mkdir -p "$dossier" "$donnees"/{config,cache} "$donnees/films/Essai (2026)"
cp jellyfin/compose.yml jellyfin/app.conf "$dossier/"
echo "JELLYFIN_VERSION=$avant" >"$dossier/.env"
cd "$dossier"
docker compose up -d --quiet-pull
prete
docker compose exec -T jellyfin /usr/lib/jellyfin-ffmpeg/ffmpeg -v error -f lavfi -i testsrc2=duration=5:size=320x240:rate=10 \
  -pix_fmt yuv420p "/films/Essai (2026)/Essai (2026).mkv"

# Le premier démarrage de Jellyfin, sans navigateur.
for _ in $(seq 30); do api GET /Startup/User >/dev/null 2>&1 && break; sleep 2; done
api POST /Startup/Configuration -d '{"UICulture":"fr","MetadataCountryCode":"FR","PreferredMetadataLanguage":"fr"}'
api POST /Startup/User -d '{"Name":"essai","Password":"essai-jetable"}'
api POST /Startup/Complete
connexion || rate "compte non créé"
api POST '/Library/VirtualFolders?name=Films&collectionType=movies&paths=%2Ffilms&refreshLibrary=true' -d '{"LibraryOptions":{}}'
for _ in $(seq 60); do
  film=$(films | jq -r '.Items[0].Id // empty')
  [[ -n $film ]] && break
  sleep 2
done
[[ -n $film ]] || rate "film introuvable"
api POST "/UserPlayedItems/$film" >/dev/null
verifier "$avant"
echo "OK    Jellyfin $avant : compte créé, film vu"

cloud-maison-maj "$app" "$apres"
prete
verifier "$apres"
echo "OK    mise à jour en $apres : compte et film vu conservés"

# Un changement fait après la mise à jour doit disparaître avec la restauration.
api DELETE "/UserPlayedItems/$film" >/dev/null
archive=$(ls /srv/sauvegardes/"$app-$avant"-*.tar.gz)
[[ $(stat -c '%a %U' "$archive") == '600 root' ]] || rate "archive lisible par d'autres"
# shellcheck source=/dev/null
. ./app.conf
docker compose down
mv "$DOSSIER_CONFIG" "$DOSSIER_CONFIG-before-restore"
tar -C "$(dirname "$DOSSIER_CONFIG")" -xpzf "$archive"
sed -i "s/^$VARIABLE_VERSION=.*/$VARIABLE_VERSION=$avant/" .env
docker compose up -d
prete
verifier "$avant"
echo "OK    archive restaurée en $avant : compte et film vu retrouvés"
rm "$archive"
