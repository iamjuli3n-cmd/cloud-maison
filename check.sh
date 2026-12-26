#!/bin/bash
# Vérifie les scripts et la configuration. Lancé avant chaque envoi et par GitHub. Ne modifie pas le dépôt.
# Usage : ./check.sh
set -uo pipefail
cd "$(dirname "$(realpath "$0")")" || exit 1
PATH=$PATH:/usr/sbin # visudo, sous Debian
echecs=0

# docker.exe : sous Windows, depuis WSL. Docker n'a pas besoin d'être démarré.
docker=docker
docker compose version &>/dev/null || docker=docker.exe

# Ubuntu récent remplace visudo par une autre version, qui refuse les expressions régulières.
visudo=visudo
command -v visudo.ws >/dev/null && visudo=visudo.ws

manquants=()
for outil in shellcheck bats jq "$visudo"; do
  command -v "$outil" >/dev/null || manquants+=("$outil")
done
"$docker" compose version </dev/null &>/dev/null || manquants+=("docker compose")
if ((${#manquants[@]})); then
  printf 'ERREUR : outil manquant : %s\n' "${manquants[@]}" >&2
  echo "Sous Debian ou Ubuntu : sudo apt install shellcheck bats jq sudo" >&2
  exit 1
fi

verifier() {
  local nom=$1 sortie
  shift
  if sortie=$("$@" 2>&1 </dev/null); then
    echo "OK    $nom"
  else
    printf 'ECHEC %s\n%s\n' "$nom" "$sortie"
    echecs=1
  fi
}

# .env n'existe que sur le serveur : l'exemple le remplace dans une copie temporaire, effacée à la fin.
# Elle est créée ici, et non dans /tmp, pour que docker.exe puisse la lire.
copie=$(mktemp -d ./.check.XXXXXX) || exit 1
trap 'rm -rf "$copie"' EXIT
composer() { "$docker" compose --env-file "$1/.env" -f "$1/compose.yml" --profile '*' config "${@:2}"; }

# Chaque image doit avoir une version précise.
images_epinglees() {
  local images image nom code=0
  images=$(composer "$1" --images | tr -d '\r') && [[ -n $images ]] || return 1
  while read -r image; do
    nom=${image%@*}
    if [[ $nom == *:latest || ( $image != *@sha256:* && ${nom##*/} != *:* ) ]]; then
      echo "version non précisée : $image"
      code=1
    fi
  done <<<"$images"
  return "$code"
}

# SC2317 et SC2329 : fausses alertes sur les fonctions appelées par une autre commande.
verifier "scripts" shellcheck -e SC2317,SC2329 installer.sh check.sh bin/* .githooks/* tests/*.bash tests/install/*.sh
verifier "règles sudo" "$visudo" -cf config/sudoers-agent
for app in apps/*/; do
  app=$(basename "$app")
  mkdir "$copie/$app"
  cp "apps/$app/compose.yml" "$copie/$app/"
  cp "apps/$app/.env.example" "$copie/$app/.env"
  verifier "$app : compose.yml" composer "$copie/$app" --quiet
  verifier "$app : versions des images" images_epinglees "$copie/$app"
done
verifier "tests" bats tests/

exit "$echecs"
