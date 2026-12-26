#!/bin/bash
# Vérifie un serveur installé. À lancer en administrateur, sur un serveur de test. Ne modifie rien.
set -uo pipefail
echecs=0

ok() {
  local nom=$1
  shift
  if "$@" &>/dev/null; then echo "OK    $nom"; else echo "ECHEC $nom"; echecs=1; fi
}
refuse() {
  local nom=$1
  shift
  if "$@" &>/dev/null; then echo "ECHEC $nom"; echecs=1; else echo "OK    $nom"; fi
}
agent() { runuser -u agent -- "$@"; }
# Demande à sudo si la commande est permise, sans la lancer.
permis() { agent sudo -n -l -- "$@"; }

[[ $EUID -eq 0 ]] || { echo "ERREUR : à lancer avec sudo" >&2; exit 1; }

echo "== Applications"
en_bonne_sante() {
  local etats
  for _ in $(seq 36); do
    etats=$(docker ps -a --format '{{.Status}}')
    [[ -n $etats ]] && ! grep -qv '(healthy)' <<<"$etats" && return
    sleep 5
  done
  return 1
}
ok "tous les conteneurs sont en bonne santé" en_bonne_sante
docker ps -a --format '      {{.Names}} : {{.Status}}'
for conf in /opt/cloud-maison/apps/*/app.conf; do
  # shellcheck source=/dev/null
  . "$conf"
  ok "$(basename "$(dirname "$conf")") répond" curl -fsS --max-time 10 "$URL_SANTE"
done

echo "== Jellyfin"
ok "tourne sans droits d'administrateur" test "$(docker exec jellyfin id -u)" = 8096
ok "lit la bibliothèque" docker exec jellyfin ls /media/films /media/series
refuse "ne peut pas écrire dans la bibliothèque" docker exec jellyfin touch /media/films/essai
refuse "ne peut pas y écrire, même en administrateur" docker exec -u 0 jellyfin touch /media/films/essai
refuse "ne voit pas les photos" docker exec -u 0 jellyfin ls /srv/photos
refuse "ne voit pas les fichiers à importer" docker exec -u 0 jellyfin ls /srv/media/import
ok "mémoire limitée à 2 Go" test "$(docker inspect -f '{{.HostConfig.Memory}}' jellyfin)" = 2147483648

echo "== Compte agent"
ok "le compte existe" id agent
refuse "pas dans le groupe docker" sh -c 'id -nG agent | grep -qw docker'
refuse "ne lit pas les photos" agent ls /srv/photos
refuse "ne lit pas les sauvegardes" agent ls /srv/sauvegardes
refuse "ne lit pas les secrets des applications" agent cat /opt/cloud-maison/apps/immich/.env
refuse "ne lit pas les réglages" agent ls /etc/cloud-maison
ok "peut afficher l'état" agent sudo -n /usr/local/sbin/cloud-maison-etat
ok "peut lancer une petite mise à jour" permis /usr/local/sbin/cloud-maison-maj immich v4.0.2
ok "peut lancer une petite mise à jour en deux nombres" permis /usr/local/sbin/cloud-maison-maj jellyfin 12.4
for version in '12.4; id' ../12.4 12.5-rc1 12; do
  refuse "ne peut pas demander la version « $version »" permis /usr/local/sbin/cloud-maison-maj jellyfin "$version"
done
refuse "ne peut pas choisir une variable" agent sudo -n RACINE=/tmp /usr/local/sbin/cloud-maison-etat
# Avec un autre dossier, la réponse serait « application inconnue ».
dossier_impose() {
  local reponse
  reponse=$(agent env RACINE=/tmp sudo -n /usr/local/sbin/cloud-maison-maj immich v0.0.1 2>&1)
  [[ $reponse == *'retour en arrière'* ]]
}
ok "les dossiers des commandes sont imposés" dossier_impose
refuse "ne peut pas lancer une grande mise à jour" permis /usr/local/sbin/cloud-maison-maj immich v5.0.0 --majeure
refuse "ne peut pas ajouter une commande" permis /usr/local/sbin/cloud-maison-maj immich 'v4.0.2; id'
refuse "ne peut pas ajouter un argument à l'état" permis /usr/local/sbin/cloud-maison-etat immich
refuse "ne peut pas envoyer d'alerte" permis /usr/local/sbin/cloud-maison-alerte info a b
refuse "ne peut pas ouvrir une session administrateur" permis /bin/bash
refuse "ne peut pas lire un fichier avec sudo" permis /bin/cat /etc/shadow

echo "== Système"
ok "version installée affichée" sh -c 'cloud-maison-etat | grep -E "^cloud-maison (v[0-9]|[0-9a-f]{7})"'
for service in docker cloud-maison-parefeu cloud-maison-sante.timer cloud-maison-veille.timer \
  cloud-maison-disques.timer cloud-maison-disques-recap.timer; do
  ok "$service actif" systemctl is-active "$service"
  ok "$service lancé au démarrage" systemctl is-enabled "$service"
done
for outil in notif smart-scan telescreen; do
  ok "$outil se lance" "/usr/local/bin/$outil" --version
done
ok "services et minuteries valides" systemd-analyze verify /etc/systemd/system/cloud-maison-*
ok "telescreen lancé au démarrage" systemctl is-enabled cloud-maison-telescreen
# Sans réglages Telegram, telescreen ne démarre pas.
if [[ -f /etc/cloud-maison/notif.env ]]; then
  ok "telescreen actif" systemctl is-active cloud-maison-telescreen
else
  refuse "telescreen attend les réglages Telegram" systemctl is-active cloud-maison-telescreen
fi
ok "pare-feu actif" sh -c 'ufw status | grep -q "^Status: active"'
ok "ports publiés filtrés" iptables -C DOCKER-USER -j CLOUD-MAISON
# cloud-maison-demarrage réessaie tant que notif n'est pas configuré.
en_echec=$(systemctl --failed --no-legend --plain | awk '$1 != "cloud-maison-demarrage.service" {print $1}')
ok "aucun service en échec${en_echec:+ : ${en_echec//$'\n'/, }}" test -z "$en_echec"

exit "$echecs"
