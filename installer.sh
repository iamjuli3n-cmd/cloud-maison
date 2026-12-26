#!/bin/bash
# Installe ou remet en état le serveur. Peut être relancé sans risque : ne touche ni aux photos,
# ni aux secrets existants, ni aux versions installées.
# Usage : sudo ./installer.sh CLE_PUBLIQUE_AGENT
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin DEBIAN_FRONTEND=noninteractive

etape() { printf '\n== %s\n' "$*"; }
erreur() { echo "ERREUR : $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || erreur "à lancer avec sudo"
[[ $# -eq 1 && -f $1 ]] || erreur "usage : sudo ./installer.sh CLE_PUBLIQUE_AGENT"
cle=$(realpath "$1")
[[ $(wc -l <"$cle") -le 1 ]] || erreur "une seule clé publique attendue"
ssh-keygen -lf "$cle" >/dev/null || erreur "clé publique invalide"
cd "$(dirname "$(realpath "$0")")"
# shellcheck source=/dev/null
. /etc/os-release
[[ $ID == debian ]] || erreur "prévu pour Debian"

etape "1/7 Mises à jour et outils"
apt-get update -q
apt-get upgrade -yq
apt-get install -yq ca-certificates curl jq smartmontools sudo ufw unattended-upgrades
install -m 644 config/52-cloud-maison-upgrades /etc/apt/apt.conf.d/

etape "2/7 Docker, depuis son dépôt officiel"
if [[ ! -s /etc/apt/keyrings/docker.asc ]]; then
  install -d -m 755 /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod 644 /etc/apt/keyrings/docker.asc
fi
cat >/etc/apt/sources.list.d/docker.sources <<FIN
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $VERSION_CODENAME
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
FIN
apt-get update -q
apt-get install -yq docker-ce docker-ce-cli containerd.io docker-compose-plugin
systemctl enable --now docker

etape "3/7 Compte agent, sans mot de passe ni accès aux photos"
id agent &>/dev/null || useradd --create-home --shell /bin/bash agent
install -d -m 700 -o agent -g agent /home/agent/.ssh
printf 'restrict,pty %s\n' "$(cat "$cle")" >/home/agent/.ssh/authorized_keys
chown agent:agent /home/agent/.ssh/authorized_keys
chmod 600 /home/agent/.ssh/authorized_keys
visudo -cqf config/sudoers-agent || erreur "règles sudo invalides"
install -m 440 config/sudoers-agent /etc/sudoers.d/cloud-maison-agent

etape "4/7 Dossiers protégés"
install -d -m 700 /etc/cloud-maison /opt/cloud-maison /opt/cloud-maison/apps /var/lib/cloud-maison
install -d -m 700 /srv/photos /srv/immich /srv/sauvegardes
# Jellyfin tourne avec son propre compte. Son numéro est aussi dans apps/jellyfin/compose.yml.
getent group jellyfin >/dev/null || groupadd --gid 8096 jellyfin
id jellyfin &>/dev/null || useradd --uid 8096 --gid 8096 --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin jellyfin
install -d -m 700 -o jellyfin -g jellyfin /srv/jellyfin /srv/jellyfin/config /srv/jellyfin/cache
install -d -m 755 /srv/media /srv/media/library /srv/media/library/films /srv/media/library/series /srv/media/import

etape "5/7 Commandes et surveillance"
# Outils du dépôt homelab, toujours dans leur dernière version publiée.
homelab=https://github.com/iamjuli3n-cmd/homelab/releases
telecharger() { curl -fsSL --retry 5 --retry-all-errors "$@"; }
# GitHub renvoie vers l'adresse de la dernière version, qui se termine par son numéro.
version=$(telecharger -o /dev/null -w '%{url_effective}' "$homelab/latest") || erreur "dernière version de homelab introuvable"
version=${version##*/}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || erreur "version de homelab inattendue : $version"
echo "homelab $version"
temporaire=$(mktemp -d)
trap 'rm -rf "$temporaire"' EXIT
for outil in notif smart-scan telescreen; do
  fichier=$outil-$version-x86_64-linux
  telecharger -o "$temporaire/$fichier.sha256" "$homelab/download/$version/$fichier.sha256"
  empreinte=$(awk '{print $1; exit}' "$temporaire/$fichier.sha256")
  sha256sum -c --status <<<"$empreinte  /usr/local/bin/$outil" 2>/dev/null && continue
  echo "Installation de $outil"
  telecharger -o "$temporaire/$fichier" "$homelab/download/$version/$fichier"
  sha256sum -c --quiet <<<"$empreinte  $temporaire/$fichier" || erreur "$fichier : téléchargement abîmé"
  install -m 755 "$temporaire/$fichier" "/usr/local/bin/$outil"
done
install -m 755 bin/cloud-maison-* /usr/local/sbin/
# Affichée par cloud-maison-etat. Le dossier appartient à l'administrateur, pas à root : Git demande une autorisation.
deployee=$(git -c safe.directory="$PWD" describe --tags --always --dirty 2>/dev/null) || deployee=inconnue
echo "$deployee" >/var/lib/cloud-maison/version
install -m 644 systemd/cloud-maison-* /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now cloud-maison-veille.timer cloud-maison-sante.timer \
  cloud-maison-disques.timer cloud-maison-disques-recap.timer
systemctl enable cloud-maison-demarrage.service cloud-maison-telescreen.service
install -m 644 config/cloud-maison-modules.conf /etc/modules-load.d/cloud-maison.conf
modprobe drivetemp || echo "Module drivetemp absent : la température des disques ne sera pas surveillée."
systemctl restart cloud-maison-telescreen.service

etape "6/7 Pare-feu : SSH et applications depuis le réseau local seulement"
carte=$(ip -4 route show default | awk '{print $5; exit}')
reseau=$(ip -4 route show dev "$carte" scope link | awk '$1 ~ "/" {print $1; exit}')
[[ -n $reseau ]] || erreur "réseau local introuvable"
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow from "$reseau" to any port 22 proto tcp >/dev/null
ufw --force enable
echo "$reseau" >/etc/cloud-maison/reseau
systemctl enable cloud-maison-parefeu.service
systemctl restart cloud-maison-parefeu.service

etape "7/7 Applications"
for source in apps/*/; do
  app=$(basename "$source") dest=/opt/cloud-maison/apps/$(basename "$source")
  install -d -m 700 "$dest"
  install -m 600 "$source/compose.yml" "$source/app.conf" "$dest/"
  if [[ ! -f $dest/.env ]]; then
    motdepasse=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
    (umask 077 && sed "s/A_GENERER/$motdepasse/" "$source/.env.example" >"$dest/.env")
  fi
  echo "Démarrage de $app (le premier téléchargement peut être long)"
  # Le site qui distribue les images limite parfois les téléchargements : trois essais.
  for _ in 1 2 3; do
    (cd "$dest" && docker compose pull --quiet --policy missing) && break
    sleep 20
  done
  (cd "$dest" && docker compose up -d --quiet-pull)
done

etape "Terminé : cloud-maison $deployee"
[[ -f /etc/cloud-maison/notif.env ]] || echo "À faire : créer /etc/cloud-maison/notif.env pour recevoir les alertes Telegram."
