#!/bin/bash
# Balanceador de carga con Nginx (capa 1). Es la única máquina a la que se llega desde mi portátil.

# Si algún comando falla, el script se para
set -e

# Cargo las variables del .env (si no existe, uso el .env.example)
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

# Para que apt no haga preguntas
export DEBIAN_FRONTEND=noninteractive

echo ">> Instalo Nginx"
apt-get update
apt-get install -y nginx

echo ">> Configuro el balanceo entre los dos servidores web"
cp /vagrant/conf/balanceador.conf /etc/nginx/sites-available/balanceador
sed -i "s/IP_WEB1/$IP_WEB1/; s/IP_WEB2/$IP_WEB2/" /etc/nginx/sites-available/balanceador
ln -sf /etc/nginx/sites-available/balanceador /etc/nginx/sites-enabled/balanceador
rm -f /etc/nginx/sites-enabled/default

# Compruebo que la configuración está bien antes de reiniciar
nginx -t
systemctl restart nginx

echo ">> Balanceador listo"
