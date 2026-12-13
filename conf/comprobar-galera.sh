#!/bin/bash
# Lo ejecuta systemd cada vez que HAProxy pregunta por el estado de este nodo (puerto 9200).
# Contesto 200 si el nodo está sincronizado con el clúster y 503 si no lo está.

# Leo la petición de HAProxy hasta la línea en blanco
# (no me hace falta para nada, pero así la conexión se cierra bien)
while read -r -t 1 linea; do
  linea=${linea%$'\r'}
  [ -z "$linea" ] && break
done

# wsrep_local_state = 4 significa Synced
ESTADO=$(timeout 3 mysql -N -e "SHOW STATUS LIKE 'wsrep_local_state'" 2>/dev/null | awk '{print $2}')

if [ "$ESTADO" = "4" ]; then
  CABECERA="HTTP/1.1 200 OK"
  MENSAJE="$(hostname): sincronizado"
else
  CABECERA="HTTP/1.1 503 Service Unavailable"
  MENSAJE="$(hostname): NO sincronizado"
fi

printf '%s\r\nContent-Type: text/plain\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s\n' \
  "$CABECERA" $(( $(printf '%s' "$MENSAJE" | wc -c) + 1 )) "$MENSAJE"
