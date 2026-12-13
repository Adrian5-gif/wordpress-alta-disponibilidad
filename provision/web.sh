#!/bin/bash
# Servidor web con Nginx (capa 2). Lo usan los dos servidores web.
# Monta WordPress por NFS y manda el PHP a PHP-FPM en serverNFS.

# Si algún comando falla, el script se para
set -e

# Cargo las variables del .env (si no existe, uso el .env.example)
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

# Para que apt no haga preguntas
export DEBIAN_FRONTEND=noninteractive

WP_PATH=/var/www/wordpress

echo ">> Instalo Nginx y el cliente NFS"
apt-get update
apt-get install -y nginx nfs-common

echo ">> Monto la carpeta de WordPress del NFS y hago que se monte sola al arrancar"
mkdir -p "$WP_PATH"
# Solo añado la línea al fstab si no está ya
if ! grep -q " $WP_PATH nfs " /etc/fstab; then
  echo "$IP_NFS:$WP_PATH $WP_PATH nfs defaults,_netdev,nofail 0 0" >> /etc/fstab
fi
systemctl daemon-reload
if ! mountpoint -q "$WP_PATH"; then
  mount "$WP_PATH"
fi
df -h "$WP_PATH"

echo ">> Configuro el sitio de Nginx"
cp /vagrant/conf/web.conf /etc/nginx/sites-available/wordpress
sed -i "s/IP_BALANCEADOR/$IP_BALANCEADOR/; s/IP_NFS/$IP_NFS/" /etc/nginx/sites-available/wordpress
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
rm -f /etc/nginx/sites-enabled/default

# Compruebo que la configuración está bien antes de reiniciar
nginx -t
systemctl restart nginx

echo ">> Servidor web $(hostname) listo"
