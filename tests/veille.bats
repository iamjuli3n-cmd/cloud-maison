#!/usr/bin/env bats
load commun

setup() {
  preparer
  export VERSION='{"tag_name":"v4.0.1"}' ALERTES='[]'
  curl() {
    local reponse
    case ${!#} in
      *releases/latest) reponse=$VERSION ;;
      *security-advisories*) reponse=$ALERTES ;;
    esac
    [[ $reponse != ECHEC ]] || return 22
    printf '%s' "$reponse"
  }
  apt-cache() { :; }
  dpkg-query() { return 1; }
  export -f curl apt-cache dpkg-query
}
veille() { run "$BATS_TEST_DIRNAME/../bin/cloud-maison-veille"; }
faille() { echo '[{"ghsa_id":"GHSA-aaaa-bbbb-cccc","severity":"high","html_url":"https://example.com"}]'; }

@test "liste vide : succès et application initialisée" {
  veille
  [ "$status" -eq 0 ]
  [ -e "$ETAT/immich-alertes-initialisees" ]
}

@test "première faille après une liste vide : signalée une seule fois" {
  veille
  ALERTES=$(faille)
  veille
  veille
  [ "$status" -eq 0 ]
  [ "$(envois)" -eq 1 ]
  grep -q '^critical|Faille de sécurité dans immich|Gravité : high' "$ENVOIS"
}

@test "failles antérieures à l'installation : ignorées" {
  ALERTES=$(faille)
  veille
  veille
  [ "$(envois)" -eq 0 ]
}

@test "GitHub injoignable : code d'erreur et raison affichée" {
  ALERTES=ECHEC
  veille
  [ "$status" -ne 0 ]
  [[ $output == *"alertes de sécurité introuvables"* ]]
  [ ! -e "$ETAT/immich-alertes-initialisees" ]
}

@test "réponses invalides : refusées" {
  for ALERTES in '' '{"message":"erreur"}' '<html>' '["texte"]' '[] []'; do
    veille
    [ "$status" -ne 0 ]
  done
  [ ! -e "$ETAT/immich-alertes-initialisees" ]
}

@test "échecs répétés puis retour : une alerte, puis un message" {
  ALERTES=ECHEC
  veille; veille
  [ "$(envois)" -eq 0 ]
  veille; veille; veille
  [ "$(envois)" -eq 1 ]
  grep -q '^warning|Vérification de immich impossible' "$ENVOIS"
  ALERTES='[]'
  veille; veille
  [ "$status" -eq 0 ]
  [ "$(envois)" -eq 2 ]
  tail -1 "$ENVOIS" | grep -q '^info|.*de nouveau'
}

@test "échecs séparés par un succès : aucune alerte" {
  for ALERTES in ECHEC ECHEC '[]' ECHEC ECHEC; do veille; done
  [ "$(envois)" -eq 0 ]
}

@test "version introuvable trois fois : alerte aussi" {
  VERSION=ECHEC
  veille; veille; veille
  [ "$status" -ne 0 ]
  [ "$(envois)" -eq 1 ]
}

@test "Telegram injoignable : nouvel essai au passage suivant" {
  ALERTES=ECHEC
  export ENVOI_KO=1
  veille; veille; veille
  unset ENVOI_KO
  veille
  [ "$(envois)" -eq 1 ]
}

@test "nouvelle version : signalée une seule fois" {
  VERSION='{"tag_name":"v4.0.2"}'
  veille; veille
  [ "$status" -eq 0 ]
  [ "$(envois)" -eq 1 ]
}

jellyfin() {
  rm -r "$RACINE/immich"
  mkdir "$RACINE/jellyfin"
  printf 'DEPOT=a/b\nVARIABLE_VERSION=VERSION\nPREFIXE_ETIQUETTE=v\n' >"$RACINE/jellyfin/app.conf"
  echo "VERSION=$1" >"$RACINE/jellyfin/.env"
  VERSION="{\"tag_name\":\"$2\"}"
}

@test "jellyfin : même version avec ou sans v, aucune annonce" {
  jellyfin 12.4 v12.4
  veille
  [ "$status" -eq 0 ]
  [ "$(envois)" -eq 0 ]
}

@test "jellyfin : version à taper annoncée, sans parler de grande version" {
  jellyfin 12.9 v12.10
  veille
  grep -q '^info|jellyfin 12.10 disponible|' "$ENVOIS"
  ! grep -q 'Grande version' "$ENVOIS"
}

@test "jellyfin : grande version signalée" {
  jellyfin 12.4 v13.0
  veille
  grep -q 'Grande version' "$ENVOIS"
}
