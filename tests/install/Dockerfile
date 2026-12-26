# Faux serveur : un Debian 13 minimal avec systemd, comme après une installation neuve.
# Un conteneur ne charge pas de modules du noyau et n'a pas d'écran : ces services y échoueraient toujours.
FROM debian:13@sha256:db311a288aef4e4e0a3c2c1de9a948150774c7a16ac449fc117c899faff8902c
RUN apt-get update -q \
  && apt-get install -yq --no-install-recommends systemd systemd-sysv dbus curl git iproute2 openssh-client \
  && rm -rf /var/lib/apt/lists/* /usr/sbin/policy-rc.d \
  && systemctl mask systemd-modules-load.service getty.target
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
