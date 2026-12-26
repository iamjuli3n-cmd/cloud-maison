#!/usr/bin/env bats
# Seulement des demandes refusées : aucune mise à jour ne peut démarrer.

maj() { run "$BATS_TEST_DIRNAME/../bin/cloud-maison-maj" "$@"; }
refuse() {
  local message=$1
  shift
  maj "$@"
  [ "$status" -ne 0 ]
  [[ $output == *"$message"* ]]
}

@test "nombre d'arguments incorrect" {
  refuse usage
  refuse usage immich
  refuse usage immich v4.0.2 --majeure encore
}

@test "nom d'application invalide" {
  for nom in '' Immich ../immich 'immich;id' 'immich autre' $'immich\nautre'; do
    refuse "application inconnue" "$nom" v4.0.2
  done
}

@test "version invalide" {
  for version in '' v4 latest v4.0.2-rc1 12.5-rc1 '12.4; id' ../12.4 12.4.1.2 'v4.0.2; id' ../v4.0.2 $'v4.0.2\nid'; do
    refuse "version invalide" immich "$version"
  done
}

@test "option inconnue" {
  refuse "option inconnue" immich v4.0.2 --force
}

@test "grande version refusée au compte agent" {
  SUDO_USER=agent refuse "réservées à l'administrateur" immich v5.0.0 --majeure
}

@test "sans sudo : refusé" {
  [ "$EUID" -ne 0 ] || skip "lancé en administrateur"
  refuse "à lancer avec sudo" immich v4.0.2
}

# Fausse application installée dans un dossier temporaire, avec de fausses commandes docker et curl.
installer_app() {
  export RACINE=$BATS_TEST_TMPDIR/apps SAUVEGARDES=$BATS_TEST_TMPDIR/sauvegardes VERROU=$BATS_TEST_TMPDIR/verrou
  export JOURNAL=$BATS_TEST_TMPDIR/journal CONFIG=$BATS_TEST_TMPDIR/donnees/config
  mkdir -p "$RACINE/$1" "$CONFIG" "$SAUVEGARDES"
  echo "comptes" >"$CONFIG/base.db"
  : >"$JOURNAL"
  id() { echo 0; }
  sleep() { :; }
  curl() {
    echo "curl ${!#}" >>"$JOURNAL"
    [[ ${!#} != *releases/tags/* || ${!#} == *"/tags/$ETIQUETTE" ]] || return 22
    echo '{"draft":false,"prerelease":false}'
  }
  docker() {
    echo "docker $* [$(sed -n 's/^VERSION=//p' .env)]" >>"$JOURNAL"
    [[ $* != *pg_dump* ]] || echo "-- PostgreSQL database dump complete"
  }
  export -f id sleep curl docker
}
jellyfin() {
  installer_app jellyfin
  printf 'DEPOT=a/b\nVARIABLE_VERSION=VERSION\nPREFIXE_ETIQUETTE=v\nURL_SANTE=http://test\nDOSSIER_CONFIG=%s\n' "$CONFIG" >"$RACINE/jellyfin/app.conf"
  echo "VERSION=$1" >"$RACINE/jellyfin/.env"
  export ETIQUETTE=v$2
}
immich() {
  installer_app immich
  printf 'DEPOT=a/b\nVARIABLE_VERSION=VERSION\nURL_SANTE=http://test\nSERVICE_BASE=database\n' >"$RACINE/immich/app.conf"
  echo "VERSION=$1" >"$RACINE/immich/.env"
  export ETIQUETTE=$2
}
version() { sed -n 's/^VERSION=//p' "$RACINE/$1/.env"; }

@test "jellyfin 12.3 vers 12.4 : acceptée, configuration archivée application arrêtée" {
  jellyfin 12.3 12.4
  maj jellyfin 12.4
  [ "$status" -eq 0 ]
  [ "$(version jellyfin)" = 12.4 ]
  grep -q 'releases/tags/v12.4$' "$JOURNAL"
  [ "$(grep -E 'stop|up' "$JOURNAL" | tr '\n' ';')" = "docker compose stop [12.3];docker compose up -d --quiet-pull [12.4];" ]
  [ "$(tar -xzOf "$SAUVEGARDES"/jellyfin-12.3-*.tar.gz config/base.db)" = comptes ]
  [ "$(stat -c %a "$SAUVEGARDES"/jellyfin-12.3-*.tar.gz)" = 600 ]
}

@test "jellyfin 12.4 vers 12.3 : retour en arrière refusé" {
  jellyfin 12.4 12.3
  refuse "retour en arrière" jellyfin 12.3
  [ ! -s "$JOURNAL" ]
}

@test "jellyfin 12.4 vers 13.0 : refusée sans --majeure, acceptée avec" {
  jellyfin 12.4 13.0
  refuse "grande version" jellyfin 13.0
  [ ! -s "$JOURNAL" ]
  maj jellyfin 13.0 --majeure
  [ "$status" -eq 0 ]
  [ "$(version jellyfin)" = 13.0 ]
}

@test "jellyfin 12.9 vers 12.10 : reconnue comme plus récente" {
  jellyfin 12.9 12.10
  maj jellyfin 12.10
  [ "$status" -eq 0 ]
  [ "$(version jellyfin)" = 12.10 ]
}

@test "version sans publication correspondante : refusée" {
  jellyfin 12.3 12.4
  refuse "n'est pas une version publiée" jellyfin v12.4
  [ "$(version jellyfin)" = 12.3 ]
}

@test "immich v4.0.1 vers v4.0.2 : base sauvegardée sans arrêt" {
  immich v4.0.1 v4.0.2
  maj immich v4.0.2
  [ "$status" -eq 0 ]
  [ "$(version immich)" = v4.0.2 ]
  ! grep -q 'compose stop' "$JOURNAL"
  zcat "$SAUVEGARDES"/immich-v4.0.1-*.sql.gz | grep -q 'dump complete'
}

@test "sauvegarde ratée : la version précédente repart" {
  jellyfin 12.3 12.4
  for panne in -czf -dzf; do
    : >"$JOURNAL"
    export panne
    tar() { [[ $* != *" $panne "* ]] && command tar "$@"; }
    export -f tar
    maj jellyfin 12.4
    [ "$status" -ne 0 ]
    [ "$(version jellyfin)" = 12.3 ]
    [ "$(tail -1 "$JOURNAL")" = "docker compose up -d --quiet-pull [12.3]" ]
    [ -z "$(ls "$SAUVEGARDES")" ]
  done
}

@test "seulement les cinq dernières sauvegardes" {
  jellyfin 12.3 12.4
  for n in 1 2 3 4 5 6; do touch -d "2026-01-0$n" "$SAUVEGARDES/jellyfin-12.$n.tar.gz"; done
  touch "$SAUVEGARDES/immich-v4.sql.gz"
  maj jellyfin 12.4
  [ "$status" -eq 0 ]
  [ "$(ls "$SAUVEGARDES"/jellyfin-* | wc -l)" -eq 5 ]
  [ -e "$SAUVEGARDES/immich-v4.sql.gz" ]
  [ ! -e "$SAUVEGARDES/jellyfin-12.1.tar.gz" ]
}
