#!/usr/bin/env bats
load commun

setup() {
  preparer
  export SERVICE=0 SAUT=0 BLOCAGE=0 APP=0 REMPLI=10
  df() { printf 'Uti%%\n %s%%\n' "$REMPLI"; }
  flock() { :; }
  curl() { return "$APP"; }
  systemctl() { return "$SERVICE"; }
  iptables() { case $* in *DOCKER-USER*) return "$SAUT" ;; *DROP) return "$BLOCAGE" ;; esac; }
  export -f df flock curl systemctl iptables
}
sante() { run "$BATS_TEST_DIRNAME/../bin/cloud-maison-sante"; }

@test "tout va bien : aucun message" {
  sante
  [ "$status" -eq 0 ]
  [ "$(envois)" -eq 0 ]
}

@test "pare-feu : une alerte par panne, puis un message au retour" {
  for panne in SERVICE SAUT BLOCAGE; do
    : >"$ENVOIS"
    printf -v "$panne" 1
    sante; sante
    [ "$(envois)" -eq 1 ]
    grep -q '^critical|Pare-feu inactif' "$ENVOIS"
    printf -v "$panne" 0
    sante; sante
    [ "$(envois)" -eq 2 ]
    tail -1 "$ENVOIS" | grep -q '^info|Pare-feu'
  done
}

@test "application et disque : comportement inchangé" {
  APP=1 REMPLI=95
  sante; sante
  [ "$(envois)" -eq 3 ]
  APP=0 REMPLI=10
  sante; sante
  [ "$(envois)" -eq 6 ]
}
