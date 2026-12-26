#!/bin/bash
# Met à jour un vrai Jellyfin avec cloud-maison-maj, puis restaure l'archive : le compte et le film déjà vu
# doivent revenir. À lancer en administrateur, sur un serveur de test uniquement.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"

app=jellyfin
dossier=/opt/cloud-maison/apps/$app
url=http://127.0.0.1:8096
avant=12.3 apres=12.4

rate() { echo "ECHEC $*" >&2; exit 1; }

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
  local nom=${1:-essai} reponse
  jeton=""
  reponse=$(api POST /Users/AuthenticateByName -d "{\"Username\":\"$nom\",\"Pw\":\"essai-jetable\"}") || return
  jeton=$(jq -r .AccessToken <<<"$reponse")
}
films() { api GET '/Items?recursive=true&includeItemTypes=Movie&enableUserData=true'; }
verifier() {
  [[ $(api GET /System/Info/Public | jq -r .Version) == "$1"* ]] || rate "version $1 attendue"
  connexion || rate "le compte a disparu"
  [[ $(films | jq -r '.Items[0].UserData.Played') == true ]] || rate "le film déjà vu a été oublié"
}

# Ce test efface les comptes de Jellyfin : jamais ailleurs que dans le faux serveur, qui est un conteneur.
systemd-detect-virt --quiet --container || rate "refusé : ce n'est pas un serveur de test"

# Repart d'un Jellyfin vide, dans la version précédente.
cd "$dossier"
docker compose down
rm -rf /srv/jellyfin/config/* /srv/jellyfin/cache/*
sed -i "s/^JELLYFIN_VERSION=.*/JELLYFIN_VERSION=$avant/" .env
docker compose up -d --quiet-pull
prete
# Fabrique un film libre de droits, sans passer par le Jellyfin installé : il ne peut pas écrire ici.
mkdir -p "/srv/media/library/films/Essai (2026)"
docker run --rm -v /srv/media/library/films:/films --entrypoint /usr/lib/jellyfin-ffmpeg/ffmpeg "docker.io/jellyfin/jellyfin:$avant" \
  -v error -f lavfi -i testsrc2=duration=5:size=640x360:rate=24 -f lavfi -i sine=duration=5 \
  -c:v libx264 -pix_fmt yuv420p -c:a aac "/films/Essai (2026)/Essai (2026).mkv"

# Le premier démarrage de Jellyfin, sans navigateur.
for _ in $(seq 30); do api GET /Startup/User >/dev/null 2>&1 && break; sleep 2; done
api POST /Startup/Configuration -d '{"UICulture":"fr","MetadataCountryCode":"FR","PreferredMetadataLanguage":"fr"}'
api POST /Startup/User -d '{"Name":"essai","Password":"essai-jetable"}'
api POST /Startup/Complete
connexion || rate "compte non créé"
api POST '/Library/VirtualFolders?name=Films&collectionType=movies&paths=%2Fmedia%2Ffilms&refreshLibrary=true' -d '{"LibraryOptions":{}}'
for _ in $(seq 60); do
  film=$(films | jq -r '.Items[0].Id // empty')
  [[ -n $film ]] && break
  sleep 2
done
[[ -n $film ]] || rate "film introuvable"
api POST "/UserPlayedItems/$film" >/dev/null
verifier "$avant"
echo "OK    Jellyfin $avant : compte créé, film vu"

lire() { api GET "/Videos/$film/stream$1" -o /tmp/lecture && [[ $(stat -c %s /tmp/lecture) -gt 10000 ]]; }
lire '?static=true' || rate "lecture directe"
lire '.mp4?videoCodec=h264&audioCodec=aac&videoBitRate=300000&width=320' || rate "lecture convertie"
echo "OK    film lu directement, puis converti"

# Deux comptes ordinaires, créés comme dans docs/jellyfin.md, sans rien changer à leurs droits.
interdit() {
  local code
  code=$(api "$@" -o /dev/null -w '%{http_code}' 2>/dev/null) || true
  [[ $code == 401 || $code == 403 ]] || rate "un compte ordinaire a reçu $code pour : $1 $2"
}
vu() { films | jq -r '.Items[0].UserData.Played'; }
for nom in alice bob; do api POST /Users/New -d "{\"Name\":\"$nom\",\"Password\":\"essai-jetable\"}" >/dev/null; done
fiche=$(api GET "/Items/$film")
reglages=$(api GET /System/Configuration)
for nom in alice bob; do
  connexion "$nom" || rate "connexion de $nom"
  lire '?static=true' || rate "$nom ne peut pas lire le film"
  interdit GET /System/Logs
  interdit POST /System/Configuration -d "$reglages"
  interdit POST /Users/New -d '{"Name":"intrus","Password":"x"}'
  interdit POST "/Items/$film" -d "$fiche"
  interdit DELETE "/Items/$film"
done
[[ -f "/srv/media/library/films/Essai (2026)/Essai (2026).mkv" ]] || rate "le film a été supprimé"
connexion alice
api POST "/UserPlayedItems/$film" >/dev/null
[[ $(vu) == true ]] || rate "historique d'alice non enregistré"
connexion bob
[[ $(vu) == false ]] || rate "bob voit l'historique d'alice"
connexion
echo "OK    comptes ordinaires : lecture permise, administration et suppression refusées, historiques séparés"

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
