#!/bin/bash
# Hago un ping desde esta máquina a todas las demás.
# Uso: bash /vagrant/comprobaciones/ping-todas.sh

ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

echo "Ping desde $(hostname):"
for maquina in "balanceador$NOMBRE $IP_BALANCEADOR" \
               "serverweb1$NOMBRE $IP_WEB1" \
               "serverweb2$NOMBRE $IP_WEB2" \
               "serverNFS$NOMBRE $IP_NFS" \
               "proxyBBDD$NOMBRE $IP_HAPROXY" \
               "serverdatos$NOMBRE $IP_DATOS1" \
               "serverdatos2$NOMBRE $IP_DATOS2" \
               "serverdatos3$NOMBRE $IP_DATOS3"; do
  set -- $maquina
  # Me salto a mí misma
  [ "$1" = "$(hostname)" ] && continue
  if ping -c 1 -W 1 "$2" > /dev/null; then
    printf "  OK     %-26s %s\n" "$1" "$2"
  else
    printf "  FALLO  %-26s %s\n" "$1" "$2"
  fi
done
