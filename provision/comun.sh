#!/bin/bash
# Lo ejecutan todas las máquinas antes de su script:
# pongo los nombres de todas las máquinas en /etc/hosts y la zona horaria.

# Si algún comando falla, el script se para
set -e

# Cargo las variables del .env (si no existe, uso el .env.example)
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

echo ">> Añado los nombres de todas las máquinas a /etc/hosts"
# Borro el bloque si ya estaba, para no repetirlo si vuelvo a ejecutar el script
sed -i '/# INICIO maquinas de la practica/,/# FIN maquinas de la practica/d' /etc/hosts
cat >> /etc/hosts <<EOF
# INICIO maquinas de la practica
$IP_BALANCEADOR balanceador$NOMBRE
$IP_WEB1 serverweb1$NOMBRE
$IP_WEB2 serverweb2$NOMBRE
$IP_NFS serverNFS$NOMBRE
$IP_HAPROXY proxyBBDD$NOMBRE
$IP_DATOS1 serverdatos$NOMBRE
$IP_DATOS2 serverdatos2$NOMBRE
$IP_DATOS3 serverdatos3$NOMBRE
# FIN maquinas de la practica
EOF

echo ">> Pongo la zona horaria de Madrid"
timedatectl set-timezone "$WP_TIMEZONE"
