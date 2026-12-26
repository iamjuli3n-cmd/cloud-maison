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
  local reseau=$1 port=$2 chemin=$3 adresse
  adresse=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$reseau\").IPAddress}}" "$nom")
  docker run --rm --network "$reseau" --entrypoint curl "$image" -fsS -o /dev/null --max-time 5 "http://$adresse:$port$chemin"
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
adresses=("immich 2283 /api/server/ping" "jellyfin 8096 /health")
for ligne in "${adresses[@]}"; do
  read -r app port chemin <<<"$ligne"
  appeler "$nom-local" "$port" "$chemin" || { echo "ECHEC $app inaccessible depuis le réseau local" >&2; exit 1; }
  echo "OK    $app accessible depuis le réseau local"
  if appeler "$nom-dehors" "$port" "$chemin" 2>/dev/null; then echo "ECHEC $app accessible depuis un autre réseau" >&2; exit 1; fi
done
# Sans le filtrage, les mêmes appels doivent passer : sinon, le test ne prouve rien.
serveur iptables -D DOCKER-USER -j CLOUD-MAISON
for ligne in "${adresses[@]}"; do
  read -r app port chemin <<<"$ligne"
  appeler "$nom-dehors" "$port" "$chemin" || { echo "ECHEC témoin : l'autre réseau ne joint pas $app" >&2; exit 1; }
  echo "OK    $app bloqué depuis un autre réseau"
done
serveur systemctl restart cloud-maison-parefeu

etape "Alerte quand Jellyfin s'arrête"
# Faux notif, qui écrit les messages dans un fichier.
serveur sh -c 'printf "#!/bin/sh\necho \"\$*\" >>/tmp/messages\n" >/usr/local/bin/notif; : >/tmp/messages'
serveur docker stop jellyfin >/dev/null
serveur cloud-maison-sante
serveur grep -q 'critical.*jellyfin ne répond plus' /tmp/messages || { echo "ECHEC aucune alerte" >&2; exit 1; }
serveur docker start jellyfin >/dev/null
sleep 15
serveur cloud-maison-sante
serveur grep -q 'info.*jellyfin.*répond de nouveau' /tmp/messages || { echo "ECHEC aucun message de retour" >&2; exit 1; }
[[ $(serveur grep -c . /tmp/messages) == 2 ]] || { echo "ECHEC messages en trop" >&2; exit 1; }
echo "OK    une alerte, puis un message de retour"

etape "Tout est bon"
