/* WordPress está detrás de un balanceador:
   la IP real del visitante llega en la cabecera X-Forwarded-For
   y, si algún día se usa HTTPS en el balanceador, el protocolo en X-Forwarded-Proto. */
if ( isset( $_SERVER['HTTP_X_FORWARDED_FOR'] ) ) {
	$ips = explode( ',', $_SERVER['HTTP_X_FORWARDED_FOR'] );
	$_SERVER['REMOTE_ADDR'] = trim( $ips[0] );
}
if ( isset( $_SERVER['HTTP_X_FORWARDED_PROTO'] ) && 'https' === $_SERVER['HTTP_X_FORWARDED_PROTO'] ) {
	$_SERVER['HTTPS'] = 'on';
}

/* La dirección del sitio es siempre la del balanceador, responda el servidor web que responda */
define( 'WP_HOME', 'URL_WORDPRESS' );
define( 'WP_SITEURL', 'URL_WORDPRESS' );

/* WordPress escribe directamente en su carpeta (la del NFS) */
define( 'FS_METHOD', 'direct' );
