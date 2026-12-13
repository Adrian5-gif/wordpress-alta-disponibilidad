#!/bin/bash
# Enseño las entradas publicadas de WordPress guardadas en este nodo.
# Uso (en un nodo de datos): sudo bash /vagrant/comprobaciones/entradas.sh

ENV_FILE=/vagrant/.env
[ -f "$ENV_FILE" ] || ENV_FILE=/vagrant/.env.example
set -a; source <(sed 's/\r$//; 1s/^\xEF\xBB\xBF//' "$ENV_FILE"); set +a

echo "Entradas publicadas en $(hostname):"
mysql "$DB_NAME" -e "SELECT ID, post_date, post_title FROM wp_posts WHERE post_type='post' AND post_status='publish' ORDER BY ID"
