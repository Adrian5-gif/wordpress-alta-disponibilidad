#!/bin/bash
# Enseño el estado del clúster visto desde este nodo: tamaño, Primary y Synced.
# Uso (en un nodo de datos): sudo bash /vagrant/comprobaciones/estado-galera.sh

echo "Estado del clúster en $(hostname):"
mysql -e "SHOW STATUS WHERE Variable_name IN ('wsrep_cluster_size','wsrep_cluster_status','wsrep_local_state_comment')"
