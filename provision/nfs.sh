#!/bin/bash
# Servidor NFS y motor PHP-FPM (capa 2).
# WordPress solo está en esta máquina. Lo comparto por NFS con los dos servidores web
# y aquí se ejecuta todo el PHP que ellos me mandan por TCP.

# Si algún comando falla, el script se para
set -e

# Cargo las variables del .env (si no existe, uso el .env.example)
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

# Para que apt no haga preguntas
export DEBIAN_FRONTEND=noninteractive

WP_PATH=/var/www/wordpress
WP_URL="http://localhost:$PUERTO_WEB"

# Para no repetir siempre lo mismo: ejecuto WP-CLI sobre la carpeta de WordPress
wpcli() {
  wp --allow-root --path="$WP_PATH" "$@"
}

echo ">> Instalo el servidor NFS, PHP-FPM con las extensiones de WordPress y el cliente de MariaDB"
apt-get update
apt-get install -y nfs-kernel-server curl mariadb-client \
  php-cli php-fpm php-mysql php-curl php-gd php-intl php-mbstring \
  php-xml php-zip php-imagick php-bcmath

PHP_VERSION=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')

echo ">> Subo el tamaño máximo de subida de PHP a 64 MB"
PHP_INI=/etc/php/$PHP_VERSION/fpm/php.ini
sed -i "s/^upload_max_filesize.*/upload_max_filesize = 64M/" "$PHP_INI"
sed -i "s/^post_max_size.*/post_max_size = 64M/"             "$PHP_INI"
sed -i "s/^memory_limit.*/memory_limit = 256M/"              "$PHP_INI"

echo ">> PHP-FPM escucha por TCP en $IP_NFS:9000 y solo acepta a los dos servidores web"
POOL=/etc/php/$PHP_VERSION/fpm/pool.d/www.conf
sed -i "s|^listen = .*|listen = $IP_NFS:9000|" "$POOL"
sed -i "s|^;\?listen.allowed_clients.*|listen.allowed_clients = $IP_WEB1,$IP_WEB2|" "$POOL"
systemctl restart "php$PHP_VERSION-fpm"

echo ">> Descargo WP-CLI"
if [ ! -x /usr/local/bin/wp ]; then
  curl -sSL -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod +x /usr/local/bin/wp
fi

# Si ya existe el wp-config.php, no descargo WordPress otra vez (así puedo repetir el script
# sin perder las imágenes subidas)
if [ -f "$WP_PATH/wp-config.php" ]; then
  echo ">> WordPress ya está descargado y configurado"
else
  echo ">> Descargo WordPress en español"
  rm -rf "$WP_PATH"
  mkdir -p "$WP_PATH"
  # Pruebo primero con WP-CLI. Si no encuentra el paquete en español,
  # lo descargo de es.wordpress.org, y si tampoco, en inglés (el idioma lo pongo después).
  if ! wpcli core download --locale="$WP_LOCALE"; then
    echo ">> WP-CLI no encuentra el paquete en español, lo descargo de es.wordpress.org"
    rm -rf "$WP_PATH"; mkdir -p "$WP_PATH"
    if ! curl -fsSL "https://es.wordpress.org/latest-$WP_LOCALE.tar.gz" | tar -xz -C "$WP_PATH" --strip-components=1; then
      echo ">> Tampoco se ha podido, descargo WordPress en inglés"
      rm -rf "$WP_PATH"; mkdir -p "$WP_PATH"
      wpcli core download
    fi
  fi

  echo ">> Creo el wp-config.php: la base de datos está detrás de HAProxy"
  # Añado al final lo que necesita WordPress para trabajar detrás del balanceador
  sed "s|URL_WORDPRESS|$WP_URL|g" /vagrant/conf/wp-config-extra.php | wpcli config create \
    --dbname="$DB_NAME" \
    --dbuser="$DB_USER" \
    --dbpass="$DB_PASSWORD" \
    --dbhost="$IP_HAPROXY" \
    --locale="$WP_LOCALE" \
    --extra-php
fi

# Si WordPress ya está instalado en la base de datos, no lo vuelvo a instalar
if wpcli core is-installed; then
  echo ">> WordPress ya está instalado, me salto la instalación"
else
  echo ">> Instalo WordPress"
  wpcli core install \
    --url="$WP_URL" \
    --title="$WP_TITLE" \
    --admin_user="$WP_ADMIN_USER" \
    --admin_password="$WP_ADMIN_PASS" \
    --admin_email="$WP_ADMIN_EMAIL" \
    --skip-email

  echo ">> Actualizo WordPress, su base de datos y la traducción"
  wpcli core update || true
  wpcli core update-db
  wpcli language core install "$WP_LOCALE" || true
  wpcli language core update || true
  wpcli site switch-language "$WP_LOCALE"
  wpcli option update WPLANG "$WP_LOCALE"

  echo ">> Zona horaria y enlaces permanentes con el nombre de la entrada"
  wpcli option update timezone_string "$WP_TIMEZONE"
  wpcli rewrite structure '/%postname%/'

  echo ">> Instalo y activo el tema $WP_THEME"
  wpcli theme install "$WP_THEME" --activate
  wpcli language theme install --all "$WP_LOCALE" || true

  echo ">> Creo una entrada propia"
  wpcli post create --post_type=post --post_status=publish --post_author=1 \
    --post_title="WordPress en alta disponibilidad" \
    --post_content="Esta web funciona con 8 máquinas: un balanceador, dos servidores web, un servidor NFS con PHP-FPM, HAProxy y un clúster MariaDB Galera de tres nodos."
fi

echo ">> Propietario y permisos de la carpeta de WordPress"
chown -R www-data:www-data "$WP_PATH"
find "$WP_PATH" -type d -exec chmod 755 {} \;
find "$WP_PATH" -type f -exec chmod 644 {} \;
chmod 640 "$WP_PATH/wp-config.php"

echo ">> Comparto la carpeta de WordPress por NFS solo con los dos servidores web (root_squash)"
# Escribo el fichero entero cada vez, así no se duplica nada si repito el script
cat > /etc/exports <<EOF
$WP_PATH $IP_WEB1(rw,sync,no_subtree_check,root_squash) $IP_WEB2(rw,sync,no_subtree_check,root_squash)
EOF
systemctl enable nfs-kernel-server
systemctl restart nfs-kernel-server
exportfs -ra
exportfs -v

echo ">> Servidor NFS y PHP-FPM listos"
