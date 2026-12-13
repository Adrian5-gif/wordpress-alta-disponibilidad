# WordPress en alta disponibilidad con 4 capas (pila LEMP + Galera)

Práctica de Implantación de Aplicaciones Web (2º ASIR, IES Albarregas).

Autor: Adrián Ríos Mendoza

## Índice

1. [Introducción](#1-introducción)
2. [Esquema y direccionamiento IP](#2-esquema-y-direccionamiento-ip)
3. [Qué hay en el repositorio](#3-qué-hay-en-el-repositorio)
4. [Cómo ponerlo en marcha](#4-cómo-ponerlo-en-marcha)
5. [Paso a paso](#5-paso-a-paso)
   - [5.1 Vagrantfile y variables](#51-vagrantfile-y-variables)
   - [5.2 Script común](#52-script-común-comunsh)
   - [5.3 Clúster MariaDB Galera](#53-clúster-mariadb-galera-galerash)
   - [5.4 HAProxy](#54-haproxy-haproxysh)
   - [5.5 Servidor NFS y PHP-FPM](#55-servidor-nfs-y-php-fpm-nfssh)
   - [5.6 Servidores web](#56-servidores-web-websh)
   - [5.7 Balanceador](#57-balanceador-balanceadorsh)
6. [Comprobaciones](#6-comprobaciones)
7. [Cómo volver a arrancar el clúster Galera después de apagar todas las máquinas](#7-cómo-volver-a-arrancar-el-clúster-galera-después-de-apagar-todas-las-máquinas)
8. [Problemas que me encontré y cómo los resolví](#8-problemas-que-me-encontré-y-cómo-los-resolví)
9. [Bibliografía](#9-bibliografía)

## 1. Introducción

En esta práctica he desplegado WordPress en alta disponibilidad, repartido en 4 capas y 8 máquinas virtuales con Debian 12. Las creo con Vagrant y VirtualBox en mi portátil.

- Capa 1: un balanceador de carga con Nginx. Es la única máquina a la que se llega desde mi portátil.
- Capa 2: dos servidores web con Nginx y un servidor NFS que además tiene PHP-FPM. WordPress solo está en el servidor NFS, y los servidores web lo montan por NFS y le mandan el PHP por TCP.
- Capa 3: HAProxy, que reparte las conexiones a la base de datos.
- Capa 4: un clúster MariaDB Galera de tres nodos, todos con los mismos datos.

La idea es que, si se cae un servidor web o un nodo de la base de datos, WordPress siga funcionando. Todo se instala solo con `vagrant up`, con un script de BASH por cada papel.

## 2. Esquema y direccionamiento IP

```
                      Mi portátil
                 http://localhost:8080
                           |
                (puerto mapeado 8080 -> 80)
                           |
 CAPA 1        balanceadorAdrianRios (Nginx)
                     192.168.10.10
                     /            \
 CAPA 2   serverweb1AdrianRios   serverweb2AdrianRios
          192.168.10.11 (Nginx)  192.168.10.12 (Nginx)
                     \            /
            NFS (ficheros)  y  PHP-FPM por TCP (9000)
                           |
              serverNFSAdrianRios (NFS + PHP-FPM)
                     192.168.10.13
                           |
 CAPA 3        proxyBBDDAdrianRios (HAProxy)
                     192.168.10.20
                /          |          \
 CAPA 4  serverdatos   serverdatos2   serverdatos3   (MariaDB Galera)
         .10.21        .10.22         .10.23
```

| Capa | Máquina | Servicio | IP | Memoria |
|---|---|---|---|---|
| 1 | balanceadorAdrianRios | Nginx (balanceador) | 192.168.10.10 | 512 MB |
| 2 | serverweb1AdrianRios | Nginx | 192.168.10.11 | 512 MB |
| 2 | serverweb2AdrianRios | Nginx | 192.168.10.12 | 512 MB |
| 2 | serverNFSAdrianRios | NFS y PHP-FPM | 192.168.10.13 | 512 MB |
| 3 | proxyBBDDAdrianRios | HAProxy | 192.168.10.20 | 512 MB |
| 4 | serverdatosAdrianRios | MariaDB Galera | 192.168.10.21 | 1024 MB |
| 4 | serverdatos2AdrianRios | MariaDB Galera | 192.168.10.22 | 1024 MB |
| 4 | serverdatos3AdrianRios | MariaDB Galera | 192.168.10.23 | 1024 MB |

Todas las máquinas están en una red interna de VirtualBox (`red_interna_AdrianRios`, 192.168.10.0/24). A esa red no llega mi portátil. La única puerta de entrada es el puerto 8080 de mi portátil, que va al puerto 80 del balanceador.

He dejado los nodos del clúster con 1 GB, como pide el enunciado. Mi portátil tiene 16 GB y, con las 8 máquinas encendidas, me quedaba memoria suficiente.

## 3. Qué hay en el repositorio

```
wordpress-alta-disponibilidad/
├── Vagrantfile                 # Crea las 8 máquinas en orden y lanza los scripts
├── .env.example                # Variables con valores de ejemplo (sin contraseñas reales)
├── .gitignore                  # Para no subir el .env ni la carpeta .vagrant
├── .gitattributes              # Para que los scripts mantengan los saltos de línea de Linux
├── provision/
│   ├── comun.sh                # Nombres de las máquinas en /etc/hosts y zona horaria
│   ├── galera.sh               # Nodo del clúster Galera (el mismo para los tres)
│   ├── haproxy.sh              # HAProxy
│   ├── nfs.sh                  # Servidor NFS, PHP-FPM y WordPress
│   ├── web.sh                  # Servidor web (el mismo para los dos)
│   └── balanceador.sh          # Balanceador
├── conf/
│   ├── balanceador.conf        # Sitio de Nginx del balanceador
│   ├── web.conf                # Sitio de Nginx de los servidores web
│   ├── wp-config-extra.php     # Lo que añado al wp-config.php para trabajar detrás del balanceador
│   └── comprobar-galera.sh     # Comprobación del estado de cada nodo para HAProxy
├── comprobaciones/             # Scripts pequeños que uso para comprobar que todo funciona
│   ├── ping-todas.sh
│   ├── estado-galera.sh
│   ├── reparto-haproxy.sh
│   └── entradas.sh
└── img/                        # Capturas de este README
```

## 4. Cómo ponerlo en marcha

Hace falta tener VirtualBox, Vagrant y Git. Yo lo he hecho desde PowerShell en Windows.

```powershell
git clone https://github.com/Adrian5-gif/wordpress-alta-disponibilidad.git
cd wordpress-alta-disponibilidad
Copy-Item .env.example .env
notepad .env
vagrant up
```

En el `.env` pongo mis contraseñas. Ese fichero no se sube a GitHub. Si no existe, los scripts usan el `.env.example` y funciona igual, pero con las contraseñas de ejemplo.

En mi portátil, el primer `vagrant up` tardó unos 50 minutos, porque crea las 8 máquinas una detrás de otra. Al terminar, WordPress está en `http://localhost:8080`.

## 5. Paso a paso

### 5.1 Vagrantfile y variables

Todo lo que puede cambiar está en el `.env`: el nombre que va detrás de cada máquina, la memoria, el puerto, las IP, el nombre del clúster, la base de datos y los datos de WordPress.

```bash
NOMBRE=AdrianRios
RAM_MAQUINA=512
RAM_GALERA=1024
PUERTO_WEB=8080

IP_BALANCEADOR=192.168.10.10
IP_WEB1=192.168.10.11
IP_WEB2=192.168.10.12
IP_NFS=192.168.10.13
IP_HAPROXY=192.168.10.20
IP_DATOS1=192.168.10.21
IP_DATOS2=192.168.10.22
IP_DATOS3=192.168.10.23

GALERA_CLUSTER=cluster_adrian
DB_NAME=wordpress
DB_USER=wp_user
DB_PASSWORD=CambiaEstaClave_BD1
```

El Vagrantfile lee el `.env` al empezar y crea las máquinas a partir de una lista. El orden de la lista es el orden en que se crean, y está pensado para que cada máquina encuentre lo que necesita: primero el clúster (el primer nodo lo crea y los otros dos se unen), luego HAProxy, luego el NFS (que ya puede instalar WordPress a través de HAProxy), luego los servidores web (que ya pueden montar el NFS) y al final el balanceador.

```ruby
MAQUINAS = [
  { nombre: "serverdatos#{N}",  ip: VARS["IP_DATOS1"],      ram: VARS["RAM_GALERA"],  script: "galera.sh", args: "primero" },
  { nombre: "serverdatos2#{N}", ip: VARS["IP_DATOS2"],      ram: VARS["RAM_GALERA"],  script: "galera.sh" },
  { nombre: "serverdatos3#{N}", ip: VARS["IP_DATOS3"],      ram: VARS["RAM_GALERA"],  script: "galera.sh" },
  { nombre: "proxyBBDD#{N}",    ip: VARS["IP_HAPROXY"],     ram: VARS["RAM_MAQUINA"], script: "haproxy.sh" },
  { nombre: "serverNFS#{N}",    ip: VARS["IP_NFS"],         ram: VARS["RAM_MAQUINA"], script: "nfs.sh" },
  { nombre: "serverweb1#{N}",   ip: VARS["IP_WEB1"],        ram: VARS["RAM_MAQUINA"], script: "web.sh" },
  { nombre: "serverweb2#{N}",   ip: VARS["IP_WEB2"],        ram: VARS["RAM_MAQUINA"], script: "web.sh" },
  { nombre: "balanceador#{N}",  ip: VARS["IP_BALANCEADOR"], ram: VARS["RAM_MAQUINA"], script: "balanceador.sh", publica: true },
]
```

Cada máquina va a la red interna, y solo el balanceador tiene el puerto mapeado:

```ruby
maquina.vm.network "private_network", ip: m[:ip], virtualbox__intnet: "red_interna_#{N}"

if m[:publica]
  maquina.vm.network "forwarded_port", guest: 80, host: VARS["PUERTO_WEB"].to_i
end
```

A cada máquina le paso dos scripts: el común y el de su papel.

### 5.2 Script común (comun.sh)

Lo ejecutan todas las máquinas. Añade los nombres de las 8 máquinas a `/etc/hosts` y pone la zona horaria de Madrid. Para que se pueda repetir sin duplicar líneas, primero borro el bloque si ya estaba:

```bash
sed -i '/# INICIO maquinas de la practica/,/# FIN maquinas de la practica/d' /etc/hosts
cat >> /etc/hosts <<EOF
# INICIO maquinas de la practica
$IP_BALANCEADOR balanceador$NOMBRE
...
# FIN maquinas de la practica
EOF
```

Todos los scripts cargan el `.env` igual. El `sed` quita los saltos de línea de Windows y la marca BOM, por si el fichero se ha editado con el Bloc de notas:

```bash
ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a
```

### 5.3 Clúster MariaDB Galera (galera.sh)

Lo usan los tres nodos. Instalo MariaDB, Galera y rsync (rsync sirve para copiar los datos a un nodo que se une al clúster).

```bash
apt-get install -y mariadb-server galera-4 rsync
```

Después escribo la configuración de Galera. Cada nodo escucha solo en su IP de la red interna:

```ini
[mysqld]
bind-address = 192.168.10.21
skip_name_resolve = 1

binlog_format = ROW
default_storage_engine = InnoDB
innodb_autoinc_lock_mode = 2

wsrep_on = ON
wsrep_provider = /usr/lib/galera/libgalera_smm.so
wsrep_cluster_name = cluster_adrian
wsrep_cluster_address = gcomm://192.168.10.21,192.168.10.22,192.168.10.23
wsrep_node_address = 192.168.10.21
wsrep_node_name = serverdatosAdrianRios
wsrep_sst_method = rsync
```

El primer nodo (al que el Vagrantfile le pasa `primero`) crea el clúster con `galera_new_cluster`. Los otros dos solo arrancan MariaDB, y como en la configuración tienen la dirección de los otros nodos, se unen. Si el nodo ya está dentro del clúster no lo reinicio, así el script se puede repetir sin problemas:

```bash
LISTO=$(mysql -N -e "SHOW STATUS LIKE 'wsrep_ready'" 2>/dev/null | awk '{print $2}' || true)

if [ "$LISTO" = "ON" ]; then
  echo ">> Este nodo ya está en el clúster, no hace falta reiniciarlo"
else
  systemctl stop mariadb
  if [ "$PRIMERO" = "primero" ] && ! otro_nodo_activo; then
    galera_new_cluster
  else
    systemctl start mariadb
  fi
fi
```

En el primer nodo creo la base de datos y el usuario de WordPress. El usuario solo puede entrar desde la IP de HAProxy, así que no se puede conectar directamente a un nodo. Galera copia los usuarios y la base de datos a los otros dos nodos.

```sql
CREATE DATABASE IF NOT EXISTS wordpress CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'wp_user'@'192.168.10.20' IDENTIFIED BY '...';
GRANT ALL PRIVILEGES ON wordpress.* TO 'wp_user'@'192.168.10.20';
```

Por último, en cada nodo preparo una pequeña comprobación para HAProxy en el puerto 9200 (`conf/comprobar-galera.sh`). systemd escucha en ese puerto y, cada vez que HAProxy pregunta, ejecuta el script. Este mira si el nodo está sincronizado (`wsrep_local_state = 4`, es decir, Synced) y contesta 200 si lo está y 503 si no:

```bash
ESTADO=$(timeout 3 mysql -N -e "SHOW STATUS LIKE 'wsrep_local_state'" 2>/dev/null | awk '{print $2}')

if [ "$ESTADO" = "4" ]; then
  CABECERA="HTTP/1.1 200 OK"
  MENSAJE="$(hostname): sincronizado"
else
  CABECERA="HTTP/1.1 503 Service Unavailable"
  MENSAJE="$(hostname): NO sincronizado"
fi
```

### 5.4 HAProxy (haproxy.sh)

HAProxy escucha en el puerto de MariaDB (3306) y reparte las conexiones entre los tres nodos por turnos. Cada 2 segundos pregunta a cada nodo por su estado en el puerto 9200, y solo le manda conexiones si contesta 200. Si un nodo falla 2 veces seguidas lo deja fuera, y cuando vuelve a contestar bien 2 veces lo vuelve a meter.

```
listen galera
    bind 192.168.10.20:3306
    balance roundrobin
    option httpchk GET /
    http-check expect status 200
    default-server check port 9200 inter 2s fall 2 rise 2
    server serverdatosAdrianRios  192.168.10.21:3306 check
    server serverdatos2AdrianRios 192.168.10.22:3306 check
    server serverdatos3AdrianRios 192.168.10.23:3306 check
```

Antes de reiniciar compruebo la configuración con `haproxy -c -f /etc/haproxy/haproxy.cfg`.

### 5.5 Servidor NFS y PHP-FPM (nfs.sh)

Instalo el servidor NFS, PHP-FPM con las extensiones de WordPress y el cliente de MariaDB:

```bash
apt-get install -y nfs-kernel-server curl mariadb-client \
  php-cli php-fpm php-mysql php-curl php-gd php-intl php-mbstring \
  php-xml php-zip php-imagick php-bcmath
```

Subo el límite de subida de PHP a 64 MB y cambio PHP-FPM para que escuche por TCP en la red interna y solo acepte peticiones de los dos servidores web:

```bash
sed -i "s|^listen = .*|listen = $IP_NFS:9000|" "$POOL"
sed -i "s|^;\?listen.allowed_clients.*|listen.allowed_clients = $IP_WEB1,$IP_WEB2|" "$POOL"
```

Después instalo WordPress con WP-CLI. En el `wp-config.php` la base de datos es la IP de HAProxy, y al final le añado lo que necesita para trabajar detrás de un balanceador (`conf/wp-config-extra.php`): la IP real del visitante sale de la cabecera `X-Forwarded-For`, se tiene en cuenta `X-Forwarded-Proto` por si algún día se usa HTTPS, y la dirección del sitio es siempre la del balanceador:

```php
if ( isset( $_SERVER['HTTP_X_FORWARDED_FOR'] ) ) {
	$ips = explode( ',', $_SERVER['HTTP_X_FORWARDED_FOR'] );
	$_SERVER['REMOTE_ADDR'] = trim( $ips[0] );
}
if ( isset( $_SERVER['HTTP_X_FORWARDED_PROTO'] ) && 'https' === $_SERVER['HTTP_X_FORWARDED_PROTO'] ) {
	$_SERVER['HTTPS'] = 'on';
}

define( 'WP_HOME', 'http://localhost:8080' );
define( 'WP_SITEURL', 'http://localhost:8080' );
```

```bash
wpcli config create --dbname="$DB_NAME" --dbuser="$DB_USER" --dbpass="$DB_PASSWORD" \
  --dbhost="$IP_HAPROXY" --locale="$WP_LOCALE" --extra-php
wpcli core install --url="$WP_URL" --title="$WP_TITLE" --admin_user="$WP_ADMIN_USER" ...
```

WordPress lleva mi nombre en el título ("Blog de Adrián Ríos"), el tema Astra y una entrada propia ("WordPress en alta disponibilidad"). Si WordPress ya está instalado, el script se salta la instalación, así no se pierde nada al repetirlo.

Por último, comparto la carpeta de WordPress por NFS solo con los dos servidores web, con `root_squash` (el root de los servidores web no es root en esta carpeta):

```
/var/www/wordpress 192.168.10.11(rw,sync,no_subtree_check,root_squash) 192.168.10.12(rw,sync,no_subtree_check,root_squash)
```

### 5.6 Servidores web (web.sh)

Lo usan los dos servidores web. Instalo Nginx y el cliente NFS, y añado la carpeta de WordPress al `/etc/fstab` para que se monte sola al arrancar. Solo añado la línea si no está ya:

```bash
if ! grep -q " $WP_PATH nfs " /etc/fstab; then
  echo "$IP_NFS:$WP_PATH $WP_PATH nfs defaults,_netdev,nofail 0 0" >> /etc/fstab
fi
```

El sitio de Nginx (`conf/web.conf`) sirve los ficheros de la carpeta montada y manda el PHP a PHP-FPM, en serverNFS, por TCP. Además, en cada respuesta añade una cabecera con el nombre del servidor, y toma la IP real del visitante de la cabecera que le pasa el balanceador, para que en el log no salga la IP del balanceador:

```nginx
set_real_ip_from 192.168.10.10;
real_ip_header X-Forwarded-For;

add_header X-Servidor $hostname always;
absolute_redirect off;

location / {
    try_files $uri $uri/ /index.php?$args;
}

location ~ \.php$ {
    include snippets/fastcgi-php.conf;
    fastcgi_pass 192.168.10.13:9000;
}
```

### 5.7 Balanceador (balanceador.sh)

El balanceador (`conf/balanceador.conf`) reparte las peticiones entre los dos servidores web. Si uno no contesta en 2 segundos, prueba con el otro, y durante 10 segundos no le manda nada al que ha fallado. También he cambiado el formato del log para que al final de cada línea salga a qué servidor web ha mandado la petición:

```nginx
log_format balanceo '$remote_addr - [$time_local] "$request" $status -> servidor: $upstream_addr';

upstream servidores_web {
    server 192.168.10.11 max_fails=1 fail_timeout=10s;
    server 192.168.10.12 max_fails=1 fail_timeout=10s;
}

server {
    listen 80 default_server;
    client_max_body_size 64m;
    access_log /var/log/nginx/access.log balanceo;

    location / {
        proxy_pass http://servidores_web;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_connect_timeout 2s;
        proxy_next_upstream error timeout http_502 http_503 http_504;
    }
}
```

## 6. Comprobaciones

Estado de las máquinas y puertos mapeados. Las 8 están encendidas y solo el balanceador tiene el puerto 80 mapeado (al 8080 de mi portátil). Las demás solo tienen el 22, que es el que usa Vagrant para entrar por SSH:

![Estado y puertos](img/01-estado-puertos.png)

Ping desde cada máquina a todas las demás, con el script `comprobaciones/ping-todas.sh`:

```powershell
foreach ($m in "balanceadorAdrianRios","serverweb1AdrianRios", ...) { vagrant ssh $m -c "bash /vagrant/comprobaciones/ping-todas.sh" }
```

![Ping 1](img/02-ping-1.png)

![Ping 2](img/02-ping-2.png)

La carpeta de WordPress montada por NFS en los dos servidores web (`df -h`):

![df -h en los servidores web](img/03-df-web.png)

PHP-FPM escuchando por TCP en serverNFS (`ss -tlnp`) y aceptando solo a los dos servidores web:

![PHP-FPM por TCP](img/04-php-fpm.png)

Estado del clúster en los tres nodos: tamaño 3, Primary y Synced:

![Estado de Galera](img/05-galera.png)

Acceso a la base de datos a través de HAProxy desde serverNFS. Las conexiones se reparten por turnos entre los tres nodos, y si intento entrar directamente a un nodo me sale `1130 - Host '192.168.10.13' is not allowed to connect`:

![Reparto de HAProxy](img/06-haproxy.png)

La comprobación que usa HAProxy, preguntando a los tres nodos por el puerto 9200:

![Comprobación de los nodos](img/06b-comprobacion-nodos.png)

WordPress desde mi portátil por el puerto mapeado:

![WordPress](img/07-wordpress.png)

Varias peticiones seguidas: responden los dos servidores web por turnos (cabecera `X-Servidor`), y en el log del balanceador se ve a qué servidor ha mandado cada una. La IP `10.0.2.2` es mi portátil visto desde la máquina virtual (es la puerta de enlace del NAT de VirtualBox):

![Cabeceras y log del balanceador](img/08-cabeceras-log.png)

En el log de un servidor web también aparece `10.0.2.2`, la IP del visitante, y no la del balanceador:

![Log de un servidor web](img/08c-log-web.png)

Subo una imagen a WordPress y la veo en los dos servidores web. Se ha guardado una sola vez en serverNFS, pero los dos la ven porque tienen montada esa carpeta:

![Imagen subida](img/09-imagen.png)

![Imagen en los dos servidores web](img/09b-imagen-en-webs.png)

Paro serverweb1 y todas las respuestas vienen de serverweb2. Al volver a arrancarlo, monta solo la carpeta del NFS y vuelve a recibir peticiones:

![serverweb1 parado](img/10-web1-parado.png)

![serverweb1 vuelve](img/10b-web1-vuelve.png)

Publico una entrada y está en los tres nodos:

![Entrada en los tres nodos](img/11-entrada-nodos.png)

Apago serverdatos3. El clúster sigue en Primary con tamaño 2, y HAProxy solo reparte entre los otros dos nodos:

![Nodo apagado](img/12-nodo-caido.png)

Con el nodo apagado, WordPress sigue funcionando y publico otra entrada ("Entrada con un nodo caído"):

![Entrada con un nodo caído](img/12-entrada-nodo-caido.png)

Vuelvo a arrancar serverdatos3. Se pone al día, vuelve a estar Synced con tamaño 3 y tiene la entrada que se publicó mientras estaba apagado:

![El nodo vuelve](img/12b-nodo-vuelve.png)

## 7. Cómo volver a arrancar el clúster Galera después de apagar todas las máquinas

Si se apagan los tres nodos, al encenderlos ninguno puede unirse a los otros, porque no queda ningún clúster en marcha al que unirse. MariaDB no arranca en ninguno y hay que volver a crear el clúster a mano, en el nodo que tenga los datos más recientes, que es el último que se apagó.

1. Apago todo con `vagrant halt`. Vagrant apaga las máquinas en orden inverso al de creación, así que el último nodo en apagarse es serverdatosAdrianRios. Al apagarse de forma ordenada, ese nodo apunta en `/var/lib/mysql/grastate.dat` que es seguro arrancar el clúster desde él (`safe_to_bootstrap: 1`).

2. Enciendo todo con `vagrant up`. Las máquinas ya están aprovisionadas, así que solo se encienden.

3. Miro en los tres nodos si MariaDB está activo y qué pone en `grastate.dat`:

   ```powershell
   foreach ($m in "serverdatosAdrianRios","serverdatos2AdrianRios","serverdatos3AdrianRios") { vagrant ssh $m -c "hostname; systemctl is-active mariadb; sudo cat /var/lib/mysql/grastate.dat" }
   ```

   En mi caso, MariaDB estaba `failed` en los tres, y solo serverdatosAdrianRios tenía `safe_to_bootstrap: 1`:

   ![Nodos parados después de encender](img/13b-nodos-parados.png)

4. En el nodo que tiene `safe_to_bootstrap: 1` creo el clúster otra vez:

   ```powershell
   vagrant ssh serverdatosAdrianRios -c "sudo galera_new_cluster"
   ```

5. En los otros dos reinicio MariaDB, y se unen al clúster:

   ```powershell
   vagrant ssh serverdatos2AdrianRios -c "sudo systemctl restart mariadb"
   vagrant ssh serverdatos3AdrianRios -c "sudo systemctl restart mariadb"
   ```

6. Compruebo que el clúster vuelve a tener 3 nodos:

   ```powershell
   vagrant ssh serverdatosAdrianRios -c "sudo bash /vagrant/comprobaciones/estado-galera.sh"
   ```

   ![Clúster arrancado otra vez](img/13c-cluster-arrancado.png)

Si las máquinas se apagan de golpe (por ejemplo, si se va la luz), puede que ningún nodo tenga `safe_to_bootstrap: 1`. En ese caso elijo el nodo con el `seqno` más alto en `grastate.dat`, cambio en ese fichero `safe_to_bootstrap: 0` por `safe_to_bootstrap: 1` y sigo desde el paso 4.

No hace falta tocar nada más: HAProxy vuelve a mandar conexiones a los nodos en cuanto están sincronizados, y WordPress vuelve a funcionar.

## 8. Problemas que me encontré y cómo los resolví

**El repositorio no existía al clonarlo.** Lancé el `git clone` antes de terminar de crear el repositorio en GitHub, así que falló y el zip del proyecto se descomprimió en Documentos. Moví los ficheros a una carpeta nueva, hice `git init -b main` y conecté el repositorio de GitHub al final, para subirlo.

**El navegador me mandaba a `localhost:8443`.** Al entrar en `http://localhost:8080` me salía `ERR_CONNECTION_REFUSED` en `localhost:8443`. Era por la práctica anterior: allí Nginx redirigía de forma permanente (301) del 8080 al 8443, y el navegador se lo había guardado. Lo comprobé en una ventana privada y lo solucioné borrando la caché del navegador.

**Al entrar en `/wp-admin` perdía el puerto 8080.** Me mandaba a `http://localhost/wp-admin/`. Cuando Nginx redirige de `/wp-admin` a `/wp-admin/`, escribe la dirección completa con su propio puerto (el 80), pero desde mi portátil hay que entrar por el 8080. Añadí `absolute_redirect off;` en el sitio de los servidores web, para que la redirección vaya sin dominio ni puerto, y volví a ejecutar solo ese script con `vagrant provision serverweb1AdrianRios serverweb2AdrianRios --provision-with papel`.

**Un nodo se quedó atascado al volver al clúster.** Al apagar serverdatos3 y volver a encenderlo, se quedó en `Joining: receiving State Transfer` y `non-Primary`, y cualquier consulta daba `ERROR 1047 WSREP has not yet prepared node for application use`. En el log se veía que había recibido los datos, pero justo después los otros nodos lo sacaron del clúster (`Sending JOIN failed: -103 (Connection was closed)`). Creo que fue porque la máquina iba muy lenta al arrancar, con las 8 máquinas encendidas a la vez. Galera no vuelve a intentarlo solo, así que reinicié MariaDB en ese nodo. Como se había quedado colgado al pararse, tuve que forzarlo con `sudo systemctl kill -s KILL mariadb`. Al arrancar otra vez se unió bien.

**Mientras ese nodo estaba atascado, WordPress no guardaba las entradas.** Publiqué una entrada y no llegó a la base de datos. Al principio HAProxy solo comprobaba si podía iniciar sesión en cada nodo (`option mysql-check`), y el nodo atascado sí dejaba iniciar sesión, aunque luego no dejaba hacer consultas. Así que HAProxy le seguía mandando conexiones. Lo cambié por la comprobación del puerto 9200, que solo da por bueno un nodo si está Synced. Después repetí la prueba de apagar un nodo y todo funcionó bien.

**WP-CLI no encontraba WordPress en español.** En la instalación salió `The requested locale (es_ES) was not found`. Ya me había pasado en la práctica anterior, así que el script tiene un plan B: si falla, descarga WordPress en español directamente de es.wordpress.org.

## 9. Bibliografía

- Material de clase de IAW, IES Albarregas (pila LEMP y Vagrant).
- Documentación de Vagrant, varias máquinas y redes privadas: https://developer.hashicorp.com/vagrant/docs/multi-machine y https://developer.hashicorp.com/vagrant/docs/networking/private_network
- Documentación de MariaDB Galera Cluster: https://mariadb.com/kb/en/galera-cluster/
- Arranque de un clúster Galera nuevo y `safe_to_bootstrap`: https://mariadb.com/kb/en/getting-started-with-mariadb-galera-cluster/
- Documentación de HAProxy (`option httpchk`, `http-check expect`): https://docs.haproxy.org/2.6/configuration.html
- Documentación de Nginx, balanceo de carga: https://nginx.org/en/docs/http/load_balancing.html
- Documentación de Nginx, módulo realip: https://nginx.org/en/docs/http/ngx_http_realip_module.html
- Documentación de Nginx, módulo core (`absolute_redirect`): https://nginx.org/en/docs/http/ngx_http_core_module.html
- Configuración de PHP-FPM (`listen`, `listen.allowed_clients`): https://www.php.net/manual/es/install.fpm.configuration.php
- Servidor NFS en Debian: https://wiki.debian.org/NFSServerSetup
- Comandos de WP-CLI: https://developer.wordpress.org/cli/commands/
- WordPress detrás de un proxy inverso: https://developer.wordpress.org/advanced-administration/security/https/

### Uso de inteligencia artificial

El 13 de diciembre de 2026 he usado dos herramientas de Anthropic:

- **Claude** (en el chat): me ayudó a preparar el Vagrantfile, los scripts de aprovisionamiento, los ficheros de configuración y los scripts de comprobación, a entender y resolver los problemas del apartado 8 y a redactar este README.
- **Claude Code** (en la terminal de mi portátil): lancé con él el primer `vagrant up` y comprobó que WordPress respondía y que el clúster tenía tres nodos. No tuvo que cambiar ningún script.

Todas las comprobaciones las he hecho yo en mi portátil, y las capturas son de mis máquinas virtuales.
