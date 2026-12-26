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
  for version in '' v4 v4.0 latest v4.0.2-rc1 'v4.0.2; id' ../v4.0.2 $'v4.0.2\nid'; do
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
