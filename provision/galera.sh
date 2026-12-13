#!/bin/bash
# Nodo del clúster MariaDB Galera (capa 4).
# Lo usan los tres nodos. Al primero le paso "primero": es el que crea el clúster,
# la base de datos y los usuarios. Los otros dos solo se unen.

# Si algún comando falla, el script se para
set -e

# Cargo las variables del .env (si no existe, uso el .env.example)
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

# Para que apt no haga preguntas
export DEBIAN_FRONTEND=noninteractive

PRIMERO=$1

# Averiguo cuál de las tres IP del clúster es la mía
MI_IP=""
for ip in $IP_DATOS1 $IP_DATOS2 $IP_DATOS3; do
  if ip -4 addr | grep -q " $ip/"; then
    MI_IP=$ip
  fi
done

echo ">> Instalo MariaDB, Galera y rsync (rsync se usa para copiar los datos al unirse un nodo)"
apt-get update
apt-get install -y mariadb-server galera-4 rsync

echo ">> Configuro Galera. El nodo solo escucha en la red interna ($MI_IP)"
# Escribo el fichero entero cada vez, así no se duplica nada si repito el script
cat > /etc/mysql/mariadb.conf.d/60-galera.cnf <<EOF
[mysqld]
# Solo escucho en la red interna
bind-address = $MI_IP
# Los usuarios van por IP, así no pierdo tiempo resolviendo nombres
skip_name_resolve = 1

# Ajustes que necesita Galera
binlog_format = ROW
default_storage_engine = InnoDB
innodb_autoinc_lock_mode = 2

# Galera
wsrep_on = ON
wsrep_provider = /usr/lib/galera/libgalera_smm.so
wsrep_cluster_name = $GALERA_CLUSTER
wsrep_cluster_address = gcomm://$IP_DATOS1,$IP_DATOS2,$IP_DATOS3
wsrep_node_address = $MI_IP
wsrep_node_name = $(hostname)
wsrep_sst_method = rsync
EOF

# Compruebo si en algún otro nodo ya está funcionando Galera (puerto 4567)
otro_nodo_activo() {
  for ip in $IP_DATOS1 $IP_DATOS2 $IP_DATOS3; do
    [ "$ip" = "$MI_IP" ] && continue
    if timeout 2 bash -c "</dev/tcp/$ip/4567" 2>/dev/null; then
      return 0
    fi
  done
  return 1
}

# Si el nodo ya está dentro del clúster, no lo toco (así puedo repetir el script)
LISTO=$(mysql -N -e "SHOW STATUS LIKE 'wsrep_ready'" 2>/dev/null | awk '{print $2}' || true)

if [ "$LISTO" = "ON" ]; then
  echo ">> Este nodo ya está en el clúster, no hace falta reiniciarlo"
else
  systemctl stop mariadb
  if [ "$PRIMERO" = "primero" ] && ! otro_nodo_activo; then
    echo ">> Soy el primer nodo y no hay clúster: lo creo con galera_new_cluster"
    galera_new_cluster
  else
    echo ">> Me uno al clúster"
    systemctl start mariadb
  fi
fi

if [ "$PRIMERO" = "primero" ]; then
  echo ">> Creo la base de datos y los usuarios (Galera los copia a los otros nodos)"
  # El usuario de WordPress solo puede entrar desde la IP de HAProxy.
  mysql <<EOF
CREATE DATABASE IF NOT EXISTS $DB_NAME CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_USER'@'$IP_HAPROXY' IDENTIFIED BY '$DB_PASSWORD';
ALTER USER '$DB_USER'@'$IP_HAPROXY' IDENTIFIED BY '$DB_PASSWORD';
GRANT ALL PRIVILEGES ON $DB_NAME.* TO '$DB_USER'@'$IP_HAPROXY';
FLUSH PRIVILEGES;
EOF
fi

echo ">> Preparo la comprobación de estado para HAProxy en el puerto 9200"
# HAProxy pregunta por HTTP a este puerto. Si el nodo está sincronizado (Synced)
# contesto 200, y si no (apagándose, uniéndose al clúster...) contesto 503
# y HAProxy deja de mandarle conexiones.
cp /vagrant/conf/comprobar-galera.sh /usr/local/bin/comprobar-galera.sh
sed -i 's/\r$//' /usr/local/bin/comprobar-galera.sh
chmod 755 /usr/local/bin/comprobar-galera.sh

# systemd escucha en el puerto 9200 y, por cada pregunta de HAProxy, ejecuta el script
cat > /etc/systemd/system/comprobar-galera.socket <<EOF
[Unit]
Description=Comprobación del estado de Galera para HAProxy

[Socket]
ListenStream=$MI_IP:9200
# Me deja escuchar en la IP aunque la red todavía no esté lista al arrancar
FreeBind=yes
Accept=yes

[Install]
WantedBy=sockets.target
EOF

cat > /etc/systemd/system/comprobar-galera@.service <<EOF
[Unit]
Description=Respuesta del estado de Galera para HAProxy

[Service]
ExecStart=/usr/local/bin/comprobar-galera.sh
StandardInput=socket
StandardOutput=socket
EOF

systemctl daemon-reload
systemctl enable comprobar-galera.socket
systemctl restart comprobar-galera.socket

echo ">> Estado del clúster visto desde $(hostname):"
mysql -e "SHOW STATUS WHERE Variable_name IN ('wsrep_cluster_size','wsrep_cluster_status','wsrep_local_state_comment')"
