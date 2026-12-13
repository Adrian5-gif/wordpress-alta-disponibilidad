# -*- mode: ruby -*-
# vi: set ft=ruby :

# WordPress en alta disponibilidad con 4 capas y 8 máquinas.
# Todo se instala solo con "vagrant up".

# Leo las variables del .env (si no existe, uso el .env.example)
fichero = File.exist?(File.join(__dir__, ".env")) ? ".env" : ".env.example"
VARS = {}
File.readlines(File.join(__dir__, fichero), chomp: true, encoding: "bom|utf-8").each do |linea|
  linea = linea.strip
  next if linea.empty? || linea.start_with?("#")
  clave, valor = linea.split("=", 2)
  VARS[clave] = valor.to_s.strip.delete('"')
end

N = VARS["NOMBRE"]

# Las máquinas se crean en este orden, para que cada una encuentre lo que necesita:
# primero el clúster, luego HAProxy, luego el NFS, luego los servidores web y al final el balanceador.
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

Vagrant.configure("2") do |config|

  # Uso Debian 12, como pide el enunciado
  config.vm.box = "debian/bookworm64"
  config.vm.box_check_update = false

  MAQUINAS.each do |m|
    config.vm.define m[:nombre] do |maquina|
      maquina.vm.hostname = m[:nombre]

      # Todas están en una red interna de VirtualBox, a la que no llega mi portátil
      maquina.vm.network "private_network", ip: m[:ip], virtualbox__intnet: "red_interna_#{N}"

      # Solo el balanceador tiene un puerto mapeado: el PUERTO_WEB de mi portátil va a su puerto 80
      if m[:publica]
        maquina.vm.network "forwarded_port", guest: 80, host: VARS["PUERTO_WEB"].to_i
      end

      maquina.vm.provider "virtualbox" do |vb|
        vb.name         = m[:nombre]
        vb.memory       = m[:ram].to_i
        vb.cpus         = 1
        # Las máquinas se crean como clones enlazados de la box: ocupan menos disco y se crean antes
        vb.linked_clone = true
      end

      # Primero lo común (nombres de las máquinas y zona horaria) y después el script de su papel
      maquina.vm.provision "comun", type: "shell", path: "provision/comun.sh"
      maquina.vm.provision "papel", type: "shell", path: "provision/#{m[:script]}", args: m[:args].to_s
    end
  end

end
