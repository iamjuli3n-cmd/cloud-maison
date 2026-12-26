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
