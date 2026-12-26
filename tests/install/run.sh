#!/bin/bash
# Installe tout sur un faux serveur jetable, deux fois de suite, puis vérifie le résultat.
# Demande Docker et environ 5 Go. Ne touche pas à la machine qui le lance. Usage : tests/install/run.sh
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/../.."

nom=cloud-maison-test-$$
image=cloud-maison-test

nettoyer() {
  local code=$?
  if ((code)); then
    echo "ECHEC : derniers messages du faux serveur" >&2
    docker exec "$nom" journalctl -n 40 --no-pager _TRANSPORT=stdout + _TRANSPORT=journal >&2 || true
  fi
  docker rm -fv "$nom" >/dev/null 2>&1 || true
  docker network rm "$nom-local" "$nom-dehors" >/dev/null 2>&1 || true
  exit "$code"
}
trap nettoyer EXIT

etape() { printf '\n##### %s\n' "$*"; }
serveur() { docker exec "$nom" "$@"; }
# Appelle Immich depuis une autre machine du réseau indiqué.
appeler() {
  local reseau=$1 adresse
  adresse=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$reseau\").IPAddress}}" "$nom")
  docker run --rm --network "$reseau" --entrypoint curl "$image" -fsS -o /dev/null --max-time 5 "http://$adresse:2283/api/server/ping"
}

etape "Faux serveur"
docker build -q -t "$image" tests/install
# Adresses choisies hors de celles que Docker attribue lui-même, dans le faux serveur aussi.
docker network create --subnet 10.231.1.0/24 "$nom-local" >/dev/null
docker network create --subnet 10.231.2.0/24 "$nom-dehors" >/dev/null
# De vrais volumes pour Docker et /srv, comme les partitions du serveur : la base refuse le disque
# superposé d'un conteneur.
docker run -d --name "$nom" --hostname serveur --network "$nom-local" --privileged --cgroupns private \
  --tmpfs /run --tmpfs /run/lock --tmpfs /tmp \
  -v /srv -v /var/lib/docker -v /var/lib/containerd "$image" >/dev/null
for _ in $(seq 30); do
  etat=$(serveur systemctl is-system-running 2>/dev/null || true)
  [[ $etat == running || $etat == degraded ]] && break
  sleep 1
done
echo "systemd : $etat"
tar --exclude='.env' -cf - . | docker exec -i "$nom" sh -c 'mkdir /root/depot && tar --no-same-owner -xf - -C /root/depot'
serveur ssh-keygen -q -t ed25519 -N '' -f /root/cle

etape "Première installation"
serveur /root/depot/installer.sh /root/cle.pub </dev/null
serveur /root/depot/tests/install/verify.sh

etape "Deuxième installation"
empreinte() { serveur sh -c 'sha256sum /opt/cloud-maison/apps/*/.env; docker ps -q --no-trunc | sort; stat -c "%n %Y" /usr/local/bin/*'; }
avant=$(empreinte)
# Faux réglages : telescreen démarre, mais aucun message ne peut partir.
serveur sh -c 'printf "TELEGRAM_BOT_TOKEN=faux\nTELEGRAM_CHAT_ID=0\n" >/etc/cloud-maison/notif.env'
serveur /root/depot/installer.sh /root/cle.pub </dev/null
serveur /root/depot/tests/install/verify.sh
[[ $(empreinte) == "$avant" ]] || { echo "ECHEC secrets, versions, conteneurs ou outils modifiés" >&2; exit 1; }
echo "OK    secrets, versions, conteneurs et outils inchangés"

etape "Mise à jour et restauration de Jellyfin"
serveur /root/depot/tests/install/update.sh </dev/null

etape "Arrêt brutal de telescreen"
processus() { serveur systemctl show -P MainPID cloud-maison-telescreen; }
ancien=$(processus)
serveur systemctl kill -s KILL cloud-maison-telescreen
sleep 15
nouveau=$(processus)
[[ $ancien != 0 && $nouveau != 0 && $nouveau != "$ancien" ]] || { echo "ECHEC telescreen n'a pas redémarré" >&2; exit 1; }
echo "OK    telescreen redémarré tout seul"

etape "Accès depuis le réseau"
docker network connect "$nom-dehors" "$nom"
appeler "$nom-local" || { echo "ECHEC Immich inaccessible depuis le réseau local" >&2; exit 1; }
echo "OK    accessible depuis le réseau local"
if appeler "$nom-dehors" 2>/dev/null; then echo "ECHEC Immich accessible depuis un autre réseau" >&2; exit 1; fi
# Sans le filtrage, le même appel doit passer : sinon, le test ne prouve rien.
serveur iptables -D DOCKER-USER -j CLOUD-MAISON
appeler "$nom-dehors" || { echo "ECHEC témoin : l'autre réseau ne joint pas le serveur" >&2; exit 1; }
echo "OK    bloqué depuis un autre réseau"

etape "Tout est bon"
