# Remplace les commandes extérieures par des fonctions : aucun accès au réseau ni au système.
preparer() {
  export RACINE=$BATS_TEST_TMPDIR/apps ETAT=$BATS_TEST_TMPDIR/etat ENVOIS=$BATS_TEST_TMPDIR/envois
  mkdir -p "$RACINE/immich"
  cp "$BATS_TEST_DIRNAME/../apps/immich/app.conf" "$RACINE/immich/"
  echo IMMICH_VERSION=v4.0.1 >"$RACINE/immich/.env"
  : >"$ENVOIS"
  cloud-maison-alerte() { [[ -z ${ENVOI_KO:-} ]] && echo "$1|$2|$3" >>"$ENVOIS"; }
  sleep() { :; }
  export -f cloud-maison-alerte sleep
}
envois() { wc -l <"$ENVOIS"; }
