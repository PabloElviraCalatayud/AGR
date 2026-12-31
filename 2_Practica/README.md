# AGR – Práctica 2: Virtualización

Administración y Gestión de Redes, curso 2026-2027. El repositorio es
autocontenido: incluye el enunciado, el plan de numeración, el código de las
dos partes y las memorias (fuentes y PDF).

```
2_Practica/
├── README.md
├── documentacion/              documentos de toda la práctica
│   ├── entregables/            PDF finales a entregar (memoria, guía, manual, diagramas...)
│   │   └── src/                fuentes Markdown y herramientas de generación
│   ├── enunciado/              enunciado y plan de numeración del laboratorio 3103
│   └── build_pdf.sh            regenera los PDF
├── 1_Parte/                    Vagrant + VirtualBox
│   ├── codigo/Vagrantfile      servidor web Node.js en una VM
│   └── documentacion/          medidas de consumo
└── 2_Parte/                    red del laboratorio 3103 con QEMU-KVM
    ├── codigo/
    │   ├── plantilla.xml       XML base de Moodle
    │   ├── xml/                XML de las 9 VMs (y del molde)
    │   ├── red.sh              prepara el anfitrión: KVM, bridges, IP de PC Profesor
    │   ├── despliegue.py       despliegue automático de toda la red
    │   ├── molde/              preparación de la imagen común (FRR, Node, servidor)
    │   └── vm/<vm>/            configuración de dentro de cada VM
    └── documentacion/          capturas, verificación de la red y pruebas del despliegue
```

## Parte 1 – Vagrant + VirtualBox

VM Ubuntu 22.04 con Node.js y
[SSR-master-server](https://github.com/gisai/SSR-master-server) como servicio
systemd, accesible en el puerto **3000** de la VM y **8080** del anfitrión.

| Elemento | Valor |
|---|---|
| Box | `bento/ubuntu-22.04` (clon enlazado) |
| Recursos | 1 CPU (tope 80 %), 1024 MB RAM (`VM_CPUS`, `VM_MEMORY`) |
| NIC 1 | NAT + port forwarding `host:8080 → guest:3000` |
| NIC 2 / NIC 3 | host-only `192.168.56.10` (servicio) y `192.168.57.10` (gestión) |
| NIC 4 (opcional) | bridge por DHCP: `BRIDGE_IF=<interfaz> vagrant up` |
| Sistema | teclado `es`, `es_ES.UTF-8`, `Europe/Madrid`, `ufw` (22 y 3000) |
| Login | se imprime la configuración del servidor |

```bash
cd 2_Practica/1_Parte/codigo/
vagrant up
vagrant ssh
curl http://localhost:8080
```

### Instalación de VirtualBox y Vagrant (Ubuntu)

```bash
# VirtualBox (repositorio de Oracle)
wget -O- https://www.virtualbox.org/download/oracle_vbox_2016.asc \
  | sudo gpg --dearmor --yes -o /usr/share/keyrings/oracle-virtualbox-2016.gpg
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/oracle-virtualbox-2016.gpg] https://download.virtualbox.org/virtualbox/debian $(lsb_release -cs) contrib" \
  | sudo tee /etc/apt/sources.list.d/virtualbox.list
sudo apt update && sudo apt install -y virtualbox-7.2 build-essential dkms linux-headers-$(uname -r)
sudo usermod -aG vboxusers $USER

# Vagrant (repositorio de HashiCorp)
wget -O- https://apt.releases.hashicorp.com/gpg \
  | sudo gpg --dearmor --yes -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
  | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install -y vagrant
```

Problemas habituales:

- **Secure Boot activo:** `modprobe vboxdrv` falla. Desactívelo en la BIOS
  (o registre la clave MOK) y ejecute `sudo /sbin/vboxconfig`.
- **`VERR_VMX_IN_VMX_ROOT_MODE` / `VERR_SVM_IN_USE`:** hay VMs de KVM
  encendidas; apáguelas (`sudo virsh shutdown <vm>`). El `Vagrantfile`
  descarga KVM y carga VirtualBox antes de arrancar.

## Parte 2 – QEMU-KVM

Réplica del laboratorio 3103 con KVM/libvirt a partir de la imagen y el XML de
Moodle: 4 routers con FRR (RA–RD), servidor web SRV (10.100.0.11:3000), un PC
en cada una de las 4 redes inferiores (PC1–PC4) y el anfitrión como PC
Profesor (10.200.0.2). Se despliega con `2_Practica/2_Parte/codigo/despliegue.py`. Detalles en
`2_Practica/2_Parte/codigo/README.md`.

```bash
cd parte2
sudo cp <imagen de Moodle>.qcow2 /var/lib/libvirt/images/lab3103/base.qcow2
sudo ./despliegue.py instalar     # dependencias (una vez)
sudo ./despliegue.py molde        # software común (una vez, ~10 min)
sudo ./despliegue.py crear        # bridges, discos, XML (lxml), define/start
sudo ./despliegue.py probar --informe /tmp/pruebas.txt
sudo ./despliegue.py consola ra   # xterm con la consola (root / agr)
sudo ./despliegue.py parar | arrancar | destruir
```

Verificado el 23/11/2026, desplegando desde cero: **36/36 pruebas**. Todas las
VMs llegan a las 18 IPs del laboratorio y al servidor web.

KVM y VirtualBox no pueden usarse a la vez: apague las VMs de la otra parte
(`vagrant halt` o `sudo ./despliegue.py parar`). `despliegue.py` y el
`Vagrantfile` cargan y descargan los módulos.

## Documentación

Todo en `2_Practica/documentacion/entregables/` (PDF) con sus fuentes Markdown en `2_Practica/documentacion/entregables/src/`:

| Documento | Contenido |
|---|---|
| `como_ejecutar.txt` | Instrucciones breves para ejecutar las dos partes |
| `memoria` (DOCX y PDF) | **Memoria completa de las partes 1 y 2** (con el código de los scripts): configuración, pruebas y consumo de la parte 1; plan de numeración, tablas de rutas, script, plan de pruebas con capturas, consumo e incidencias de la parte 2 |
| `guia_paso_a_paso` | **La práctica completa paso a paso**: cada orden, qué hace, qué debe salir y los problemas encontrados |
| `requisitos_punto_a_punto` | **Cada requisito del enunciado**: cita, qué pide, cómo se ha implementado, dónde está, cómo se comprueba y estado |
| `red_laboratorio_3103` | Memoria de la red de la parte 2: diagrama, plan de numeración, tablas de rutas, tabla de accesos, plan de pruebas, consumo e incidencias |
| `diagrama_red_lab3103` (PDF/PNG) | Diagrama de red: equipos, bridges, tarjetas, puertos del plano e IPs |
| `diagrama_construccion_lab3103` (PDF/PNG) | El mismo diagrama con la orden con que se creó cada enlace y cada equipo |
| `manual_usuario` | Manual de uso de las dos partes |

Para regenerar los PDF: `2_Practica/documentacion/build_pdf.sh` (requiere `pandoc`, Chromium/Chrome y, para la memoria, LibreOffice y `python3-docx`).
