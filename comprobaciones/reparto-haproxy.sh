#!/bin/bash
# Me conecto varias veces a la base de datos a través de HAProxy y miro qué nodo me atiende.
# Después intento entrar directamente a un nodo, sin pasar por HAProxy.
# Uso (en serverNFS): bash /vagrant/comprobaciones/reparto-haproxy.sh

ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

echo "Conexiones a través de HAProxy ($IP_HAPROXY):"
for i in 1 2 3 4 5 6; do
  NODO=$(mysql -h "$IP_HAPROXY" -u "$DB_USER" -p"$DB_PASSWORD" -N -e "SELECT @@hostname")
  echo "  Conexión $i: me atiende $NODO"
done

echo
echo "Conexión directa a serverdatos$NOMBRE ($IP_DATOS1), sin pasar por HAProxy:"
mysql -h "$IP_DATOS1" -u "$DB_USER" -p"$DB_PASSWORD" -e "SELECT @@hostname"
