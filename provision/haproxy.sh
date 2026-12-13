#!/bin/bash
# Balanceador de base de datos con HAProxy (capa 3).
# Reparte las conexiones entre los tres nodos de Galera y deja de usar el que cae.

# Si algún comando falla, el script se para
set -e

# Cargo las variables del .env (si no existe, uso el .env.example)
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

# Para que apt no haga preguntas
export DEBIAN_FRONTEND=noninteractive

echo ">> Instalo HAProxy"
apt-get update
apt-get install -y haproxy curl

echo ">> Configuro HAProxy"
# Escribo el fichero entero cada vez, así no se duplica nada si repito el script
cat > /etc/haproxy/haproxy.cfg <<EOF
global
    log /dev/log local0
    user haproxy
    group haproxy
    daemon

defaults
    log     global
    mode    tcp
    option  tcplog
    timeout connect 5s
    timeout client  1h
    timeout server  1h

# Escucho en el puerto de MariaDB y reparto las conexiones por turnos (roundrobin).
# Cada 2 segundos pregunto a cada nodo por su estado en el puerto 9200:
# solo le mando conexiones si contesta 200 (nodo Synced). Si falla 2 veces seguidas
# lo dejo fuera, y cuando vuelve a contestar bien 2 veces lo vuelvo a meter.
listen galera
    bind $IP_HAPROXY:3306
    balance roundrobin
    option httpchk GET /
    http-check expect status 200
    default-server check port 9200 inter 2s fall 2 rise 2
    server serverdatos$NOMBRE  $IP_DATOS1:3306 check
    server serverdatos2$NOMBRE $IP_DATOS2:3306 check
    server serverdatos3$NOMBRE $IP_DATOS3:3306 check
EOF

# Compruebo que la configuración está bien antes de reiniciar
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable haproxy
systemctl restart haproxy

echo ">> HAProxy configurado"
