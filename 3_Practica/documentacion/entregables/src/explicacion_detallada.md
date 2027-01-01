---
title: "Explicación detallada de la práctica 3"
subtitle: "AGR — Contenedores: LXC, red definida por software con Docker y Kubernetes"
author: "Pablo Elvira Calatayud"
lang: es
---

# 0. Cómo leer este documento

La memoria (`memoria.pdf`) es el entregable formal. Tiene el formato de la
memoria de referencia y, por eso, es breve. Este documento va aparte y la
complementa: explica **todo** con detalle.

- Qué pide exactamente el enunciado y dónde se cumple cada punto.
- Los conceptos que hay que entender para seguir la práctica: contenedores,
  redes de Linux, FRR, fluentd y Kubernetes.
- Qué hace cada bloque de cada script, línea a línea donde hace falta, y **por
  qué** se ha hecho así y no de otra forma.
- Qué ficheros se generan y qué significa cada campo.
- Cómo se ha comprobado que funciona: el plan de pruebas y los resultados reales.
- Qué problemas aparecieron durante el desarrollo y cómo se resolvieron.

Está ordenado como la práctica: primero LXC, después la red con Docker y por
último Kubernetes. Cada parte se puede leer por separado. Para repetir la
práctica a mano, orden a orden y con las capturas de cada paso, está la
`guia_paso_a_paso.pdf`, que remite a los apartados de este documento.

## 0.1 Convenciones

| Prompt | Dónde se ejecuta |
|---|---|
| `$ orden` | En el **anfitrión** (nuestro PC, Ubuntu), como usuario normal |
| `$ sudo orden` | En el anfitrión, como root |
| `root@web1:/#` | **Dentro** de un contenedor LXC (con `lxc-attach`) |
| `/ #` | Dentro de un contenedor Docker (con `docker exec -it <c> sh`) |
| `rb#` | Dentro de `vtysh`, la consola de FRR de un router |

En los bloques de código, `...` indica que se ha omitido parte de la salida.
Todas las salidas que se muestran son reales, de nuestras ejecuciones; cuando
algo es sólo un esquema se dice expresamente.

## 0.2 Ficheros de la práctica

```
3_Practica/
├── README.md                       resumen y órdenes de cada parte
├── documentacion/
│   ├── entregables/                memoria (Word y PDF), este documento, guía paso a paso, cómo ejecutar
│   │   └── src/                    fuentes Markdown, imágenes y herramientas de generación
│   ├── enunciado/                  enunciado de la práctica
│   ├── capturas_memoria/           capturas recortadas de la memoria
│   └── build_pdf.sh                regenera los PDF de la práctica
├── 1_Parte/
│   ├── codigo/desplegar_lxc.sh     parte 1: servidor Node.js en LXC (+ balanceador)
│   └── documentacion/              capturas
├── 2_Parte/
│   ├── codigo/
│   │   ├── despliegue.py           parte 2: genera y despliega la red 3103 con Docker
│   │   ├── docker-compose.yml      (generado) 10 contenedores y 9 redes
│   │   ├── routers/<r>/frr.conf    (generado) rutas estáticas de cada router
│   │   ├── routers/vtysh.conf      (generado) configuración integrada de FRR
│   │   ├── routers/arranque.sh     (generado) arranque de los routers
│   │   ├── servidor/Dockerfile     (generado) imagen del servidor web
│   │   ├── fluentd/fluent.conf     (generado) recogida de registros
│   │   └── logs/                   (en ejecución) datos que guarda fluentd
│   └── documentacion/              capturas y salidas de las pruebas
└── 3_Parte/
    ├── codigo/
    │   ├── actividades.sh          parte 3: ejecuta paso a paso las 5 actividades
    │   └── manifiestos/            Pod, ReplicaSet y Deployment en YAML
    └── documentacion/              capturas y salida de la actividad 1
```

## 0.3 Equipo y requisitos

Hemos usado nuestro propio equipo: un AMD Ryzen 7 7700X con 30 GiB de RAM y
Ubuntu 26.04. Necesitamos lo siguiente:

| Software | Para qué | Cómo se instala |
|---|---|---|
| Docker Engine y el plugin Compose | Parte 2, y minikube en la parte 3 | Repositorio oficial de Docker |
| Python 3 y PyYAML | `despliegue.py` genera el YAML de Compose | `sudo apt install python3-yaml` |
| LXC | Parte 1 | Lo instala `desplegar_lxc.sh` si falta |
| kubectl y minikube | Parte 3 | Los instala `actividades.sh preparar` |
| `traceroute` y `curl` en el anfitrión | Plan de pruebas de la parte 2 | `sudo apt install traceroute curl` |

Para que minikube use Docker sin `sudo`, nuestro usuario debe pertenecer al
grupo `docker`:

```
$ sudo usermod -aG docker $USER && newgrp docker
$ docker ps          # debe funcionar sin sudo
```

> **Importante:** la parte 1 (LXC) usa la red 10.0.3.0/24, que es también la
> RED 3 del laboratorio en la parte 2 y en la práctica 2. No se deben
> desplegar a la vez. Los scripts lo comprueban y avisan.

# 1. El enunciado y cómo se cumple

El enunciado (`3_Practica/documentacion/enunciado/Practica_3_enunciado.pdf`) tiene tres
partes.

1. **Contenerización con LXC.** Un script que despliegue un contenedor Linux
   con un servidor web Node.js accesible desde el anfitrión. El script debe
   instalar Node, descargar el código del servidor de GitHub y ejecutarlo,
   usando los comandos propios de LXC. Se valora desplegar varias instancias o
   una arquitectura de microservicios.
2. **Red definida por software con Docker.** Un script que genere el fichero
   Docker Compose y despliegue la red del laboratorio 3103. Los routers deben
   tener la Software Routing Suite (FRR) con rutas estáticas para que haya
   conectividad global. El servidor debe tener un servicio web, y fluentd debe
   recoger los datos de, al menos, los servicios FRR. Hay que entregar el
   script y los ficheros de configuración, y una memoria con el plan de
   numeración (con un dibujo), las tablas de enrutamiento y el plan de pruebas.
3. **Kubernetes.** Una memoria que explique cinco actividades con pods,
   ReplicaSets y Deployments.

## 1.1 Parte 1: LXC

| Requisito del enunciado | Cómo se cumple | Dónde comprobarlo |
|---|---|---|
| Script que despliega un contenedor Linux | `desplegar_lxc.sh crear` crea un contenedor Ubuntu 22.04 | Apartado 3.3 |
| Instalar el framework de Node | Node.js 22 desde NodeSource, dentro del contenedor | `instalar_web` |
| Descargar el código de GitHub | `git clone` de SSR-master-server | `instalar_web` |
| Ejecutarlo | Servicio systemd `ssr-server` (`node app.js`) | `systemctl status ssr-server` |
| Accesible desde el anfitrión | `http://<IP del contenedor>:3000/` por `lxcbr0` | `probar`, captura del navegador |
| Usar los comandos específicos de LXC | `lxc-create`, `lxc-start`, `lxc-attach`, `lxc-info`, `lxc-ls`, `lxc-stop`, `lxc-destroy` | Todo el script |
| Adicional: varias instancias | `crear -n N`: `web1`…`webN` y el balanceador nginx `lb` | Captura `lxc_estado` |

## 1.2 Parte 2: Docker

| Requisito del enunciado | Cómo se cumple | Dónde comprobarlo |
|---|---|---|
| El script genera el Docker Compose | `despliegue.py generar` escribe `docker-compose.yml` desde el plan de numeración | Apartado 4.5 |
| Red del laboratorio 3103 | 4 routers, servidor, un PC por cada red inferior y 9 redes | Apartado 4.2 |
| Una subred puede sustituirse por el anfitrión | Opcional. Se mantienen los 4 PCs y el anfitrión hace de PC Profesor | Apartado 4.2 |
| Software Routing Suite en los routers | Imagen oficial `frrouting/frr:v8.4.1` | Apartado 4.5.2 |
| Rutas estáticas y conectividad global | 13 rutas estáticas en `frr.conf` | Apartado 4.3 y pruebas 1 a 5 |
| Servicio web en el servidor | SSR-master-server (el mismo de la parte 1) | Prueba 1 y captura del navegador |
| fluentd recoge los datos de FRR | Contenedor `fluentd` y *logging driver* `fluentd` en los routers | Apartado 4.7 |
| Compose modificado para ello | `logging`, `healthcheck`, `depends_on`, servicio `fluentd` | Apartado 4.5.1 |
| Los datos se guardan en la ruta indicada | `logs/frr/<router>.<fecha>.log` | Prueba 6 y orden `logs` |
| Las máquinas inferiores acceden a la web | `wget` desde pc1 a pc4 | Prueba 3 |
| El anfitrión accede a la web | `curl` desde el anfitrión, a través de RA | Prueba 1 |
| Plan de numeración con dibujo | `topologia_docker.png` y tablas | Apartado 4.2 |
| Tablas de enrutamiento | Tabla de rutas y `show ip route` de cada router | Apartado 4.3 |
| Plan de pruebas | `despliegue.py probar`: 41 pruebas en 6 bloques | Apartado 4.8 |
| Configuraciones adicionales | Ver apartado 4.10 | Apartado 4.10 |

## 1.3 Parte 3: Kubernetes

| Actividad | Cómo se hace | Apartado |
|---|---|---|
| 1. Pod nginx alpine por línea de comandos, port forwarding y navegador | `kubectl run` y `kubectl port-forward` | 5.4 |
| 2. Pod `app: server` en YAML y ReplicaSet que lo adopta | `2-pod-server.yaml`, `2-rs-server.yaml`, `ownerReferences` | 5.5 |
| 3. ReplicaSet con 2 réplicas de 2 contenedores | `3-rs-server.yaml`; análisis y solución manual | 5.6 |
| 4. Deployment de 3 réplicas, actualización a python 3.6 anotada, logs | `4-deployment-v1.yaml`, `4-deployment-v2.yaml` | 5.7 |
| 5. Actualización a python 3.7, historial y vuelta a la versión 1 sin tocar el YAML | `5-deployment-v3.yaml`, `rollout history`, `rollout undo` | 5.8 |

# 2. Conceptos previos

## 2.1 Máquina virtual y contenedor

En la práctica 2 usamos **máquinas virtuales** (KVM). Un hipervisor emula el
hardware y cada máquina arranca su propio kernel. El aislamiento es fuerte,
pero cada máquina consume la memoria de un sistema completo y tarda en
arrancar.

Un **contenedor** no emula nada. Es un grupo de procesos normales del
anfitrión, que comparten su kernel, pero que el kernel aísla para que crean
estar solos en la máquina. Arranca en segundos o menos y apenas consume más
memoria que los procesos que ejecuta. A cambio, todos los contenedores
dependen del mismo kernel: no se puede, por ejemplo, ejecutar un contenedor
con kernel de Windows sobre Linux.

## 2.2 Namespaces y cgroups

El aislamiento de los contenedores se basa en dos mecanismos del kernel de
Linux.

Los **namespaces** dan a cada contenedor su propia «vista» de un recurso:

| Namespace | Qué aísla | Consecuencia en la práctica |
|---|---|---|
| `net` | Interfaces, direcciones, tablas de rutas, cortafuegos | Cada router tiene su propia tabla de rutas |
| `pid` | Numeración de procesos | Dentro del contenedor, el primer proceso es el PID 1 |
| `mnt` | Sistema de ficheros visible | Cada contenedor ve su propio `/` |
| `uts` | Nombre de la máquina | `hostname ra` en el router RA |
| `ipc` | Memoria compartida y colas de mensajes | |
| `user` | Identificadores de usuario | Contenedores sin privilegios |

Los **cgroups** limitan y contabilizan los recursos de cada grupo de procesos:
CPU, memoria y E/S.

El namespace de red es el más importante en esta práctica. Cada router de la
parte 2 es un namespace de red distinto, con sus interfaces y su tabla de
rutas propias: por eso puede comportarse como un router real.

## 2.3 LXC, Docker y Kubernetes

Las tres partes usan contenedores, pero con filosofías distintas:

| | LXC | Docker | Kubernetes |
|---|---|---|---|
| Tipo | Contenedor de **sistema** | Contenedor de **aplicación** | **Orquestador** de contenedores |
| Qué ejecuta | Un sistema completo, con systemd y sus servicios | Normalmente un único proceso principal | Pods (uno o varios contenedores) en un clúster |
| Ciclo de vida | Largo, se administra como una VM ligera | Desechable: se borra y se vuelve a crear desde la imagen | Lo gestionan controladores que mantienen el estado deseado |
| Configuración | Órdenes `lxc-*` y ficheros en `/var/lib/lxc` | Imágenes (`Dockerfile`) y Docker Compose (YAML) | Manifiestos YAML que se aplican con `kubectl apply` |
| En la práctica | Servidor Node.js instalado «a mano» dentro | Red de 10 contenedores generada por un script | Pods, ReplicaSets y Deployments |

## 2.4 Redes de Linux que aparecen en la práctica

- **Puente (*bridge*).** Es un switch de capa 2 implementado en el kernel.
  `lxcbr0` (LXC), `docker0` y los `dk-*` (Docker) son puentes. Si el puente
  tiene una dirección IP, el anfitrión forma parte de esa red; si no la tiene,
  el anfitrión sólo conmuta tramas entre los equipos conectados.
- **Par veth.** Es un «cable virtual» con dos extremos. Uno queda dentro del
  contenedor (se ve como `eth0`, `eth1`...) y el otro se conecta al puente del
  anfitrión. Así se enchufa cada contenedor a cada red.
- **Tabla de rutas.** Cada namespace de red tiene la suya. Una ruta dice: para
  llegar a tal destino, envía el paquete a tal siguiente salto. La **ruta por
  defecto** (`0.0.0.0/0`) se usa cuando ninguna otra coincide.
- **Reenvío IP (`ip_forward`).** Si vale 1, el kernel reenvía los paquetes que
  no van dirigidos a él: es lo que convierte un equipo en router.
- **NAT (MASQUERADE).** Reescribe la dirección de origen de los paquetes que
  salen hacia Internet con la dirección del anfitrión. Lo usan LXC y Docker
  para dar salida a sus contenedores.
- **iptables y la cadena FORWARD.** Filtran los paquetes que el anfitrión
  reenvía. Docker pone la política de FORWARD en DROP y ofrece la cadena
  `DOCKER-USER` para las reglas del usuario. Esto afecta a LXC (apartado
  3.3.3).
- **`br_netfilter`.** Con este módulo cargado (Docker lo carga), las tramas que
  atraviesan un puente pasan también por iptables
  (`bridge-nf-call-iptables=1`). Desde la versión 28, Docker añade además en
  la tabla `raw` reglas que descartan los paquetes dirigidos a un contenedor
  que no llegan por la red de ese contenedor. Las dos cosas afectan a la parte
  2 (apartado 4.5.1).
- **NetworkManager.** Es el gestor de red de Ubuntu de escritorio. Si adopta
  un puente que no ha creado él, como `lxcbr0`, puede quitarle su ruta. Esto
  afecta a LXC (apartado 3.3.3).


# 3. Parte 1: contenerización con LXC

## 3.1 Cómo funciona LXC

LXC (*Linux Containers*) crea contenedores de sistema. Cada uno tiene su
propio sistema de ficheros raíz, con una distribución completa, y arranca su
propio `init` (systemd en Ubuntu). Dentro se trabaja como en una máquina
virtual: `apt`, `systemctl`, usuarios... pero comparte el kernel del
anfitrión.

Lo que interesa saber para seguir el script:

- **Dónde viven los contenedores.** En `/var/lib/lxc/<nombre>/`: el fichero
  `config` y el directorio `rootfs/` con el sistema de ficheros. Los crea root,
  así que son contenedores **con privilegios** (en `lxc-ls -f` aparece
  `UNPRIVILEGED false`).
- **La plantilla `download`.** `lxc-create -t download` no instala la
  distribución paquete a paquete: descarga una imagen ya preparada del
  servidor de imágenes de linuxcontainers.org y la guarda en caché en
  `/var/cache/lxc`. La segunda vez es mucho más rápido.
- **La red `lxcbr0`.** El servicio `lxc-net` crea el puente `lxcbr0` con la
  dirección 10.0.3.1/24 y lanza `dnsmasq` en él, que hace de servidor DHCP
  (reparte 10.0.3.2 a 10.0.3.254) y de DNS. También añade una regla
  MASQUERADE para que los contenedores salgan a Internet con la dirección del
  anfitrión. Cada contenedor se conecta a `lxcbr0` con un par veth.
- **Ejecutar órdenes dentro.** `lxc-attach -n <c> -- <orden>` ejecuta una
  orden dentro de los namespaces del contenedor. Es el «comando específico
  para ejecutar acciones dentro de los contenedores» al que se refiere el
  enunciado. Así se instala todo sin SSH ni consola.

Las órdenes de LXC que usa el script son:

| Orden | Qué hace |
|---|---|
| `lxc-create -n web1 -t download -- --dist ubuntu --release jammy --arch amd64` | Crea el contenedor `web1` a partir de la imagen de Ubuntu 22.04 |
| `lxc-start -n web1` | Arranca el contenedor (en segundo plano) |
| `lxc-attach -n web1 -- orden` | Ejecuta una orden dentro del contenedor |
| `lxc-info -n web1 -iH` | Muestra sus direcciones IP (`-i`) sin adornos (`-H`) |
| `lxc-ls -1` y `lxc-ls -f` | Lista los contenedores: uno por línea, o en tabla con estado y direcciones |
| `lxc-stop -n web1 -k` | Lo para inmediatamente (*kill*), sin apagado ordenado |
| `lxc-destroy -n web1` | Borra el contenedor y su sistema de ficheros |

## 3.2 Qué se despliega

Con `crear -n 3` el script crea tres instancias del servidor web y un
balanceador:

```
            Anfitrión (navegador, curl)                       Internet
                       │ 10.0.3.1                                 ▲
     ──────────────────┴──────── lxcbr0  10.0.3.0/24 ─────────────┘ NAT
         │                 │                 │                 │
   ┌─────┴─────┐     ┌─────┴─────┐     ┌─────┴─────┐     ┌─────┴─────┐
   │    lb     │     │   web1    │     │   web2    │     │   web3    │
   │ nginx :80 │     │ node :3000│     │ node :3000│     │ node :3000│
   └───────────┘     └───────────┘     └───────────┘     └───────────┘
        reparte las peticiones entre web1, web2 y web3 (round robin)
```

Cada `webN` es un Ubuntu 22.04 con Node.js 22 y el servidor
[SSR-master-server](https://github.com/gisai/SSR-master-server) como servicio
systemd en el puerto 3000. Es una aplicación Express que registra medidas de
sensores (temperatura, humedad, CO2 y volátiles) que le llegan con peticiones
a `/record`. Responde `Saving: ...`, añade la medida a un fichero CSV y
permite consultar esos ficheros en `/logs`.

El contenedor `lb` tiene nginx, que recibe las peticiones en el puerto 80 y
las reparte entre las instancias. Añade a cada respuesta la cabecera
`X-Instancia`, con la instancia que la ha atendido, para que se vea el
reparto.

Una petición al balanceador sigue este camino: el navegador del anfitrión
pide `http://10.0.3.208/`. El paquete sale por `lxcbr0`, porque el anfitrión
tiene la dirección 10.0.3.1 en esa red, y llega a `lb`. nginx elige una
instancia y abre otra conexión a `10.0.3.x:3000`. La respuesta vuelve al
anfitrión por el mismo camino, con la cabecera añadida.

## 3.3 El script `desplegar_lxc.sh`, bloque a bloque

El script está escrito en bash. Tiene una función por cada paso y una orden
por cada acción: `crear [-n N]`, `probar`, `estado` y `destruir`. Pasa
`bash -n` y `shellcheck` sin avisos.

### 3.3.1 Cabecera y modo estricto

```bash
set -euo pipefail

REPO="https://github.com/gisai/SSR-master-server.git"
DISTRO=(--dist ubuntu --release jammy --arch amd64)
PUERTO=3000
```

`set -euo pipefail` activa el modo estricto de bash:

- `-e`: el script termina en cuanto una orden falla. Así no sigue instalando
  sobre un contenedor que no ha arrancado.
- `-u`: usar una variable no definida es un error, en vez de una cadena vacía
  silenciosa.
- `-o pipefail`: una tubería (`a | b`) falla si falla cualquiera de sus
  órdenes, no sólo la última.

Por eso las órdenes que pueden fallar sin que sea un error llevan `|| true`:
por ejemplo, `lxc-start` sobre un contenedor ya arrancado.

`DISTRO` es un *array* de bash. Así, `"${DISTRO[@]}"` se expande en seis
argumentos separados (`--dist`, `ubuntu`...), y no en una sola cadena.

### 3.3.2 Funciones auxiliares

```bash
info() { echo -e "\033[1;36m>>>\033[0m $*"; }
error() { echo -e "\033[1;31mERROR:\033[0m $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || error "ejecute como root: sudo $0 $*"

instancias() { lxc-ls -1 2>/dev/null | grep -E '^web[0-9]+$' | sort -V || true; }
ip_de() { lxc-info -n "$1" -iH 2>/dev/null | grep -m1 -E '^[0-9]+\.' || true; }
dentro() { local c=$1; shift; lxc-attach -n "$c" --clear-env -- env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"; }
```

- `info` y `error` escriben mensajes en color con códigos ANSI. `error` escribe
  en la salida de errores (`>&2`) y termina con código 1.
- La comprobación de `id -u` obliga a ejecutar el script como root, porque LXC
  con privilegios lo necesita.
- `instancias` lista los contenedores `web<número>`. `sort -V` ordena de forma
  natural, para que `web10` vaya detrás de `web9` y no detrás de `web1`.
- `ip_de` obtiene la dirección IPv4 de un contenedor. `lxc-info -iH` devuelve
  una línea por dirección (IPv4 e IPv6), y `grep -m1 -E '^[0-9]+\.'` se queda
  con la primera que empieza por número y punto: la IPv4.
- `dentro` ejecuta una orden dentro de un contenedor. `--clear-env` evita que
  las variables de entorno del anfitrión (idioma, variables de `sudo`...)
  pasen al contenedor. Como el entorno queda vacío, hay que darle un `PATH`
  con `env`.

### 3.3.3 `preparar_anfitrion`: requisitos del anfitrión

```bash
# Red de LXC (valores por defecto de lxc-net, que /etc/default/lxc-net puede cambiar)
LXC_BRIDGE=lxcbr0; LXC_ADDR=10.0.3.1; LXC_NETWORK=10.0.3.0/24
[ -f /etc/default/lxc-net ] && . /etc/default/lxc-net
UNIDAD_CORTAFUEGOS=/etc/systemd/system/lxc-docker-user.service

preparar_anfitrion() {
    if ! command -v lxc-create >/dev/null; then
        info "Instalando LXC"
        apt-get update -q && apt-get install -y -q lxc lxc-templates
    fi
    systemctl start lxc-net
    # LXC usa 10.0.3.0/24, que también es la RED 3 del laboratorio (prácticas 2 y 3)
    if ip route | grep -q '^10\.0\.3\.0/24 via'; then
        error "la RED 3 del laboratorio (10.0.3.0/24) está desplegada: elimínela antes (destruir)"
    fi
    # NetworkManager puede adoptar el puente de LXC y su ruta desaparece: el
    # anfitrión enviaría los paquetes de los contenedores a su router de casa
    if command -v nmcli >/dev/null &&
        nmcli -t -f DEVICE,STATE device 2>/dev/null | grep -q "^$LXC_BRIDGE:connected"; then
        printf '[keyfile]\nunmanaged-devices=interface-name:%s;interface-name:veth*\n' \
            "$LXC_BRIDGE" > /etc/NetworkManager/conf.d/lxc.conf
        systemctl reload NetworkManager
        info "NetworkManager deja de gestionar $LXC_BRIDGE (/etc/NetworkManager/conf.d/lxc.conf)"
    fi
    if ! ip route show "$LXC_NETWORK" | grep -q "dev $LXC_BRIDGE"; then
        ip route replace "$LXC_NETWORK" dev "$LXC_BRIDGE" proto kernel scope link src "$LXC_ADDR"
        info "Repuesta la ruta $LXC_NETWORK por $LXC_BRIDGE"
    fi
    # Docker deja el reenvío del cortafuegos en DROP: se permite el de lxcbr0 (lo
    # necesitan la salida a Internet y el balanceador). Las reglas de iptables se
    # pierden al reiniciar: una unidad de systemd las vuelve a poner en cada arranque.
    if iptables -L DOCKER-USER -n >/dev/null 2>&1; then
        cat > "$UNIDAD_CORTAFUEGOS" <<FIN
[Unit]
Description=Permite el tráfico de $LXC_BRIDGE en el cortafuegos de Docker (desplegar_lxc.sh)
After=docker.service lxc-net.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'for s in -i -o; do iptables -C DOCKER-USER \$\$s $LXC_BRIDGE -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER \$\$s $LXC_BRIDGE -j ACCEPT; done'

[Install]
WantedBy=multi-user.target
FIN
        systemctl daemon-reload
        systemctl enable -q lxc-docker-user.service
        systemctl restart lxc-docker-user.service
    fi
}
```

Las variables `LXC_*` son la red de LXC. Se leen de `/etc/default/lxc-net`
si existe, por si se ha cambiado la red por defecto. La función hace cinco
cosas:

1. **Instala LXC** si no está (`lxc` y `lxc-templates`) y arranca `lxc-net`,
   que crea `lxcbr0`.
2. **Comprueba que no esté desplegada la RED 3** del laboratorio. La red de LXC
   (10.0.3.0/24) coincide con la RED 3 de la parte 2 y de la práctica 2.
   Cuando esas redes están desplegadas, el anfitrión tiene una ruta
   `10.0.3.0/24 via 10.200.0.1`. Si existe, se aborta: las direcciones de LXC
   serían inalcanzables.
3. **Saca `lxcbr0` de NetworkManager.** En Ubuntu de escritorio,
   NetworkManager puede adoptar el puente que crea `lxc-net` («connected
   (externally)» en `nmcli device`) y quitarle su ruta. Sin la ruta
   10.0.3.0/24, el anfitrión envía los paquetes para los contenedores a su
   router de casa y no llega a ellos. El fichero
   `/etc/NetworkManager/conf.d/lxc.conf` le indica que no gestione `lxcbr0`
   ni los extremos veth.
4. **Repone la ruta de la red de LXC** si falta, con los mismos datos que le da
   el kernel al poner la dirección en el puente (`proto kernel scope link`).
5. **Permite el reenvío de `lxcbr0` si Docker está instalado.** Al arrancar,
   Docker pone la política de la cadena FORWARD de iptables en DROP, para
   aislar sus contenedores. Pero los paquetes de los contenedores LXC hacia
   Internet también se reenvían por el anfitrión, así que se descartarían y
   `apt` o `git clone` no funcionarían dentro. Docker reserva la cadena
   `DOCKER-USER`, que se evalúa al principio de FORWARD, para las reglas del
   usuario. Hacen falta dos reglas, una por sentido: `-i lxcbr0` (entra por
   `lxcbr0`) y `-o lxcbr0` (sale por `lxcbr0`). Como las reglas de iptables se
   pierden al reiniciar, el script no las pone directamente: crea la unidad de
   systemd `lxc-docker-user.service`, que las añade en cada arranque después de
   Docker y de `lxc-net` (`After=`). `iptables -C` comprueba si la regla ya
   existe, para no duplicarla. En el fichero de la unidad, systemd interpreta
   `$`, así que la variable del bucle se escribe `$$s` (en el *here-document*
   del script aparece como `\$\$s` para que bash no la sustituya).

### 3.3.4 `esperar_red` y `crear_contenedor`

```bash
esperar_red() {
    local c=$1
    for _ in $(seq 1 60); do
        [ -n "$(ip_de "$c")" ] && dentro "$c" getent hosts github.com >/dev/null 2>&1 && return 0
        sleep 2
    done
    error "$c no tiene red (¿lxc-net en marcha? ¿cortafuegos?)"
}

crear_contenedor() {
    local c=$1
    if ! lxc-info -n "$c" >/dev/null 2>&1; then
        info "Creando el contenedor $c (Ubuntu 22.04)"
        lxc-create -n "$c" -t download -- "${DISTRO[@]}"
    fi
    # que arranque solo al encender el PC (servicio lxc)
    grep -q '^lxc.start.auto' "/var/lib/lxc/$c/config" ||
        echo "lxc.start.auto = 1" >> "/var/lib/lxc/$c/config"
    lxc-start -n "$c" 2>/dev/null || true      # ya arrancado: no es un error
    esperar_red "$c"
}
```

`crear_contenedor` sólo crea el contenedor si no existe (`lxc-info` falla si
no existe). Así el script es **idempotente**: se puede ejecutar otra vez sin
romper nada. Los argumentos que van detrás de `--` en `lxc-create` no son para
LXC, sino para la plantilla `download`: la distribución, la versión y la
arquitectura.

La línea `lxc.start.auto = 1` en la configuración del contenedor
(`/var/lib/lxc/<nombre>/config`) hace que el servicio `lxc` lo arranque al
encender el PC. Sin ella, después de reiniciar el contenedor está parado y
`lxc-attach` falla con «Failed to get init pid».

Justo después de `lxc-start` el contenedor todavía no tiene red: systemd está
arrancando y el cliente DHCP aún no ha pedido dirección. `esperar_red` espera,
hasta 2 minutos, a que se cumplan dos condiciones:

- que tenga dirección IP (se la ha dado el `dnsmasq` de `lxcbr0`);
- que resuelva nombres (`getent hosts github.com`), porque lo siguiente es
  `apt-get` y `git clone`.

### 3.3.5 `instalar_web`: Node.js, el servidor y el servicio systemd

Es el núcleo de la parte 1. Ejecuta un script de bash completo dentro del
contenedor:

```bash
dentro "$c" bash -euo pipefail -c "
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -q && apt-get install -y -q curl ca-certificates git
    if ! node -v 2>/dev/null | grep -q '^v22'; then
        curl -fsSL https://deb.nodesource.com/setup_22.x | bash - && apt-get install -y -q nodejs
    fi
    id -u nodeapp >/dev/null 2>&1 || useradd --system --create-home nodeapp
    [ -d /opt/ssr-master-server/.git ] || git clone --depth 1 $REPO /opt/ssr-master-server
    cd /opt/ssr-master-server && npm install --omit=dev --no-audit --no-fund
    mkdir -p public/logs && chown -R nodeapp:nodeapp /opt/ssr-master-server
    cat > /etc/systemd/system/ssr-server.service <<'EOF'
    ...
EOF
    systemctl daemon-reload && systemctl enable --now ssr-server
    systemctl restart ssr-server"
```

El texto va entre comillas dobles. Por eso `$REPO` se sustituye **en el
anfitrión**, antes de enviarlo al contenedor, donde esa variable no existe.

Línea a línea:

1. `DEBIAN_FRONTEND=noninteractive`: `apt` no hace preguntas interactivas,
   como la zona horaria, que dejarían el script esperando.
2. `apt-get install curl ca-certificates git`: las herramientas para
   descargar. La imagen de Ubuntu es mínima y no las trae.
3. **Node.js 22 desde NodeSource.** Ubuntu 22.04 trae Node.js 12, demasiado
   antiguo para las dependencias actuales. El script de NodeSource
   (`setup_22.x`) añade su repositorio APT y su clave, y después se instala el
   paquete `nodejs`, que incluye `npm`. Antes se comprueba si ya está
   (`node -v` empieza por `v22`), para no repetirlo.
4. `useradd --system --create-home nodeapp`: el servidor no se ejecuta como
   root, sino con un usuario de sistema sin privilegios (principio de mínimo
   privilegio). Si alguien comprometiera la aplicación, no tendría el control
   del contenedor.
5. `git clone --depth 1`: descarga sólo la última versión, sin el historial.
   Si ya existe, no se clona otra vez.
6. `npm install --omit=dev --no-audit --no-fund`: instala sólo las dependencias
   de producción, sin el informe de vulnerabilidades ni los mensajes de
   financiación.
7. `mkdir -p public/logs`: es la carpeta donde la aplicación guarda los datos
   que recibe por `/record`, en un fichero CSV por nodo y por día
   (`<id_nodo>-<año>-<mes>-<día>.csv`). La web los lista en `/logs`. Con
   `chown`, todo pasa a ser de `nodeapp` para que pueda escribir.
8. **El servicio systemd**, que se explica a continuación.
9. `systemctl daemon-reload` hace que systemd lea la unidad nueva.
   `enable --now` la habilita para el arranque y la inicia ya. El `restart`
   final hace que, si se repite el script, el servidor use la versión nueva.

La unidad systemd es:

```ini
[Unit]
Description=SSR-master-server (Node.js) en LXC
After=network-online.target

[Service]
User=nodeapp
WorkingDirectory=/opt/ssr-master-server
ExecStart=/usr/bin/node app.js
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

| Campo | Significado |
|---|---|
| `After=network-online.target` | Arranca cuando la red ya está configurada |
| `User=nodeapp` | Usuario con el que se ejecuta el proceso |
| `WorkingDirectory` | Directorio de trabajo: la aplicación busca sus ficheros de forma relativa |
| `ExecStart=/usr/bin/node app.js` | Orden que lanza el servidor |
| `Restart=on-failure` | Si el proceso muere con error, systemd lo vuelve a lanzar |
| `WantedBy=multi-user.target` | Con `enable`, arranca en cada inicio del contenedor |

Gracias al servicio systemd, el servidor no depende de una terminal abierta,
se reinicia si falla y vuelve a arrancar si se reinicia el contenedor.

> **Por qué `node app.js` y no `npm start`.** El `package.json` del servidor
> define `npm start` como `nodemon ./bin/www`, y falla por dos motivos.
> Primero, `nodemon` (una herramienta de desarrollo que reinicia el servidor
> cuando cambia el código) no está entre las dependencias. Segundo, aunque
> estuviera: `bin/www` carga `app.js`, que ya abre el puerto 3000 con
> `app.listen(3000)`, y después lo vuelve a abrir con `server.listen(port)`.
> La segunda apertura falla con `EADDRINUSE` (dirección en uso) y el proceso
> termina. Lanzando directamente `app.js`, el puerto sólo se abre una vez.

### 3.3.6 `crear_balanceador`: nginx delante de las instancias

```bash
crear_balanceador() {
    local servidores=""
    for c in $(instancias); do servidores+="        server $(ip_de "$c"):$PUERTO;"$'\n'; done
    crear_contenedor lb
    dentro lb bash -euo pipefail -c "
        export DEBIAN_FRONTEND=noninteractive
        command -v nginx >/dev/null || { apt-get update -q && apt-get install -y -q nginx; }
        cat > /etc/nginx/sites-available/default <<'EOF'
upstream ssr {
$servidores}
server {
    listen 80;
    location / {
        proxy_pass http://ssr;
        add_header X-Instancia \$upstream_addr;
    }
}
EOF
        nginx -t && systemctl reload nginx"
}
```

1. **Lista de servidores.** Se construye en el anfitrión, porque es el
   anfitrión quien conoce las direcciones de las instancias (`ip_de`). Queda
   una línea `server 10.0.3.x:3000;` por cada instancia.
2. **Contenedor `lb`.** Se crea igual que las instancias y se le instala
   nginx.
3. **Configuración de nginx.** Sustituye el sitio por defecto de Ubuntu
   (`sites-available/default`, enlazado desde `sites-enabled`):
   - `upstream ssr { ... }` define el grupo de servidores. Por defecto, nginx
     reparte las peticiones en **round robin**: una a cada uno por turnos.
   - `listen 80` y `proxy_pass http://ssr` reciben las peticiones en el puerto
     80 y las reenvían al grupo.
   - `add_header X-Instancia $upstream_addr` añade una cabecera con la
     dirección y el puerto de la instancia que ha respondido. El `$` va
     escapado (`\$`) para que bash no lo sustituya en el anfitrión y nginx
     reciba su propia variable `$upstream_addr`.
4. `nginx -t` valida la configuración antes de aplicarla, y `systemctl reload`
   la aplica sin cortar las conexiones en curso.

### 3.3.7 Órdenes `crear`, `estado`, `probar` y `destruir`

```bash
cmd_crear() {
    local n=1
    [ "${1:-}" = "-n" ] && n=${2:?falta el número de instancias}
    preparar_anfitrion
    for i in $(seq 1 "$n"); do
        crear_contenedor "web$i"
        instalar_web "web$i"
        esperar_web "http://$(ip_de "web$i"):$PUERTO/" || error "web$i no responde"
    done
    [ "$n" -gt 1 ] && crear_balanceador
    cmd_estado
    ...
}
```

`crear` prepara el anfitrión y, por cada instancia, crea el contenedor,
instala el servidor y espera a que responda (`esperar_web` hace hasta 30
intentos con `curl -fs`; `-f` hace que un error HTTP cuente como fallo). Si
hay más de una instancia, crea el balanceador. Al final muestra el estado.

`estado` muestra `lxc-ls -f` (nombre, estado, IPv4, IPv6...) y la URL de cada
instancia y del balanceador.

`probar` es el plan de pruebas. Usa una función interna `probar <descripción>
<orden>` que ejecuta la orden con `eval`, cuenta los aciertos y escribe `OK` o
`FALLO`. Primero comprueba que el anfitrión tiene la ruta de la red de LXC
por `lxcbr0` (apartado 3.3.3). Después, para cada instancia, comprueba cinco
cosas:

| Prueba | Orden | Qué demuestra |
|---|---|---|
| Arranque automático | `lxc.start.auto = 1` en `/var/lib/lxc/<c>/config` | El contenedor arranca solo con el PC |
| Servicio activo | `systemctl is-active ssr-server` dentro | systemd mantiene el servidor en marcha |
| Puerto 3000 dentro del contenedor | `curl http://localhost:3000/` dentro | La aplicación responde |
| Anfitrión a la instancia | `curl http://<IP>:3000/` desde el anfitrión | Es accesible desde el anfitrión (lo que pide el enunciado) |
| Escritura de datos | `curl '.../record?id_nodo=...'`, y buscar `Saving` | La aplicación funciona y puede escribir en disco |

Si existe el balanceador, comprueba también que responde y hace 6 peticiones
mostrando la cabecera `X-Instancia` de cada respuesta. Con tres instancias
deben salir las tres direcciones por turnos. El resultado final es
`Resultado: aciertos/total`, y el código de salida es 0 sólo si todo es
correcto. Con tres instancias son 17 pruebas.

`destruir` para (`lxc-stop -k`) y borra (`lxc-destroy`) las instancias y el
balanceador, desactiva y borra la unidad `lxc-docker-user.service` y quita sus
reglas de `DOCKER-USER`. No desinstala LXC ni vuelve a dar `lxcbr0` a
NetworkManager.

Al final, un `case` elige la función según el primer argumento. Sin
argumentos, o con uno desconocido, muestra la ayuda: las líneas 2 a 16 del
propio script.

## 3.4 Ejecución y resultados

```
$ cd 3_Practica/1_Parte/codigo
$ sudo ./desplegar_lxc.sh crear -n 3
$ sudo ./desplegar_lxc.sh probar
```

La primera vez tarda unos minutos, sobre todo por las descargas: la imagen
de Ubuntu, Node.js y los paquetes de npm. Al terminar, `estado` muestra los
cuatro contenedores en marcha con su dirección en `lxcbr0` y la URL de cada
uno:

![](3_Practica/1_Parte/documentacion/capturas/lxc_estado.png){width="85%"}

Desde el navegador del anfitrión se accede a la primera instancia, en
`http://10.0.3.229:3000/`:

![](3_Practica/1_Parte/documentacion/capturas/lxc_web.png){width="85%"}

## 3.5 Comprobaciones manuales útiles

```
$ sudo lxc-ls -f                                         # contenedores, estado y direcciones
$ sudo lxc-attach -n web1 -- systemctl status ssr-server # estado del servicio
$ sudo lxc-attach -n web1 -- journalctl -u ssr-server -n 20   # salida del servidor
$ sudo lxc-attach -n web1 -- ss -ltnp                    # puertos en escucha (node en 3000)
$ sudo lxc-attach -n web1                                # shell dentro del contenedor
$ curl -sI http://10.0.3.208/ | grep -i x-instancia      # instancia que atiende
$ cat /var/lib/lxc/web1/config                           # configuración del contenedor
$ ip addr show lxcbr0                                    # el puente de LXC (10.0.3.1)
$ ip route show 10.0.3.0/24                              # ruta de la red de LXC por lxcbr0
$ nmcli device | grep lxcbr0                             # "unmanaged": NetworkManager no lo toca
$ systemctl status lxc-docker-user                       # reglas de DOCKER-USER en cada arranque
```

## 3.6 Decisiones y problemas encontrados

| Problema o decisión | Solución |
|---|---|
| `npm start` falla con `EADDRINUSE` | Lanzar `node app.js` (apartado 3.3.5) |
| Con Docker instalado, los contenedores LXC no salían a Internet | Reglas `ACCEPT` para `lxcbr0` en `DOCKER-USER`, puestas en cada arranque por una unidad de systemd |
| NetworkManager adoptaba `lxcbr0` y desaparecía la ruta 10.0.3.0/24 | `lxcbr0` sin gestionar (`/etc/NetworkManager/conf.d/lxc.conf`) y la ruta repuesta |
| Tras reiniciar el PC, `lxc-attach` fallaba con «Failed to get init pid» | Arranque automático de los contenedores (`lxc.start.auto = 1`) |
| La red de LXC coincide con la RED 3 del laboratorio | El script comprueba la ruta y aborta con un mensaje claro |
| Node.js de Ubuntu 22.04 demasiado antiguo (v12) | Node.js 22 desde NodeSource |
| Repetir el script no debe romper nada | Todo es idempotente: se comprueba antes de crear, clonar o instalar |
| El servidor debe sobrevivir a reinicios | Servicio systemd habilitado, con `Restart=on-failure` |
| Usuario con el que se ejecuta el servidor | Usuario de sistema `nodeapp`, sin privilegios |


# 4. Parte 2: red definida por software con Docker

## 4.1 Conceptos

### 4.1.1 Docker y Docker Compose

- **Imagen.** Es una plantilla de solo lectura con el sistema de ficheros de
  una aplicación, organizada en capas. Se descarga de un registro (Docker Hub)
  o se construye con un `Dockerfile`. En la práctica usamos
  `frrouting/frr:v8.4.1`, `alpine:3.20`, `fluent/fluentd:v1.19-2` y una imagen
  propia para el servidor, construida desde `node:22-alpine`.
- **Contenedor.** Es una imagen en ejecución, con una capa de escritura
  propia. Se puede borrar y volver a crear desde la imagen cuando se quiera.
- **Docker Compose.** Describe en un fichero YAML un conjunto de contenedores
  (servicios), redes y volúmenes. `docker compose up -d` lo crea todo y
  `docker compose down` lo borra. Todo pertenece a un **proyecto**, que aquí
  se llama `lab3103`.
- **Red bridge de Docker.** Por cada red, Docker crea un puente de Linux en el
  anfitrión y conecta a él cada contenedor con un par veth. El gestor de
  direcciones (IPAM) asigna la subred y la **puerta de enlace**. Normalmente
  la puerta de enlace es la dirección del puente en el anfitrión, y Docker la
  pone como ruta por defecto de los contenedores.
- **Capacidades (*capabilities*).** El root de un contenedor no tiene todos
  los privilegios del root del anfitrión. Por ejemplo, sin `NET_ADMIN` no
  puede cambiar su tabla de rutas. `cap_add` concede las que hagan falta.
- **`sysctls`.** Son parámetros del kernel que se fijan dentro del namespace
  del contenedor, como `net.ipv4.ip_forward`.
- **Logging driver.** Decide adónde va lo que un contenedor escribe en su
  salida estándar. Por defecto se guarda en un fichero JSON en el anfitrión
  (`json-file`). Con el driver `fluentd`, Docker lo envía a un servidor
  fluentd.
- **Healthcheck.** Es una orden que Docker ejecuta periódicamente para saber
  si un contenedor está sano. Con `depends_on: condition: service_healthy`,
  Compose no arranca un servicio hasta que el otro está sano.

### 4.1.2 FRR (Free Range Routing)

FRR es la *Software Routing Suite* del enunciado. Es un conjunto de demonios de
encaminamiento para Linux, sucesor de Quagga. Cada protocolo es un proceso:

| Demonio | Función |
|---|---|
| `zebra` | Gestiona las interfaces y escribe las rutas elegidas en la tabla del kernel |
| `staticd` | Rutas estáticas (las que usamos) |
| `bgpd`, `ospfd`, `ripd`... | Protocolos dinámicos (no se usan en esta práctica) |
| `watchfrr` | Supervisor: arranca los demonios y los vuelve a lanzar si mueren |
| `vtysh` | Consola integrada, con una sintaxis parecida a la de Cisco IOS |

La configuración integrada está en un único fichero, `/etc/frr/frr.conf`.
Las rutas tienen la forma `ip route <destino> <siguiente salto>`.

En `show ip route`, la primera letra indica el origen de la ruta: `C`,
directamente conectada, o `S`, estática. `>` indica que es la ruta elegida y
`*` que está instalada en el kernel. Una ruta `S>*` es una ruta estática
activa.

El enunciado pide «instalar» la Software Routing Suite en los routers. Con
Docker, eso se hace eligiendo una imagen que ya la trae instalada: la imagen
oficial de FRR. Es el mismo criterio que con el servidor web: el software se
instala al construir la imagen, no en cada arranque, y cada router nace con
FRR listo.

### 4.1.3 fluentd

fluentd es un recolector de datos. Su configuración se organiza en tres tipos
de bloque:

- `<source>`: por dónde entran los datos. Aquí es `forward`, el protocolo que
  usa el logging driver de Docker, en el puerto 24224.
- `<match etiqueta>`: qué hacer con los registros cuya etiqueta coincide. Aquí
  se escriben en ficheros (`@type file`).
- `<buffer>`: cómo se acumulan los registros antes de escribirlos: en trozos
  (*chunks*), que se vuelcan a disco cada cierto tiempo.

Cada registro lleva una **etiqueta** (*tag*): `frr.ra`, `frr.rb`... o
`web.srv`. Con ella fluentd decide adónde va.

## 4.2 Plan de numeración

![Red del laboratorio 3103 (enunciado)](3_Practica/documentacion/entregables/src/img/red_enunciado.png){width="55%"}

Seguimos el plano del laboratorio 3103, el mismo de la práctica 2: 4 routers
(RA, RB, RC y RD), el servidor web SRV, un PC en cada una de las 4 redes
inferiores y el PC del profesor, que es el anfitrión.

![Topología desplegada con Docker](3_Practica/documentacion/entregables/src/img/topologia_docker.png)

### 4.2.1 Redes

| Red (Compose) | Subred | Puente | Uso | Puerta de enlace de Docker |
|---|---|---|---|---|
| `srv` | 10.100.0.0/24 | `dk-srv` | Red de servidores (RA y SRV) | 10.100.0.254 (sin asignar) |
| `prof` | 10.200.0.0/30 | `dk-prof` | PC Profesor: RA y el anfitrión | **10.200.0.2 = el anfitrión** |
| `ab` | 10.1.0.0/29 | `dk-ab` | Enlace RA–RB | 10.1.0.6 (sin asignar) |
| `bc` | 10.2.0.0/29 | `dk-bc` | Enlace RB–RC | 10.2.0.6 (sin asignar) |
| `bd` | 10.3.0.0/29 | `dk-bd` | Enlace RB–RD | 10.3.0.6 (sin asignar) |
| `red1` | 10.0.1.0/24 | `dk-red1` | RED 1 (RC y PC1) | 10.0.1.254 (sin asignar) |
| `red2` | 10.0.2.0/24 | `dk-red2` | RED 2 (RC y PC2) | 10.0.2.254 (sin asignar) |
| `red3` | 10.0.3.0/24 | `dk-red3` | RED 3 (RD y PC3) | 10.0.3.254 (sin asignar) |
| `red4` | 10.0.4.0/24 | `dk-red4` | RED 4 (RD y PC4) | 10.0.4.254 (sin asignar) |

### 4.2.2 Equipos

| Contenedor | Papel | Direcciones | Puerta de enlace |
|---|---|---|---|
| `ra` | Router | srv 10.100.0.1, ab 10.1.0.1, prof 10.200.0.1 | (FRR) |
| `rb` | Router | ab 10.1.0.2, bc 10.2.0.1, bd 10.3.0.1 | (FRR) |
| `rc` | Router | bc 10.2.0.2, red1 10.0.1.1, red2 10.0.2.1 | (FRR) |
| `rd` | Router | bd 10.3.0.2, red3 10.0.3.1, red4 10.0.4.1 | (FRR) |
| `srv` | Servidor web | 10.100.0.11 | 10.100.0.1 (RA) |
| `pc1` a `pc4` | PC | 10.0.N.10 | 10.0.N.1 (RC o RD) |
| anfitrión | PC Profesor | 10.200.0.2 (en `dk-prof`) | rutas al laboratorio vía 10.200.0.1 (RA) |
| `fluentd` | Registros | red `lab3103_default`; puerto 127.0.0.1:24224 | |

La regla es la misma que en la práctica 2: en cada red, el router tiene la .1;
los equipos finales, la .10 (la .11 el servidor).

### 4.2.3 Por qué los enlaces son /29 y no /30

En el plano, los enlaces entre routers son /30. Una /30 tiene 4 direcciones,
de las que sólo dos son utilizables (.1 y .2): justo las de los dos routers.
Pero Docker exige una puerta de enlace dentro de cada subred, y esa dirección
no puede tenerla ningún contenedor. En una /30 no cabe una tercera dirección.

Con /29 hay 6 direcciones utilizables (.1 a .6). Los routers conservan la .1 y
la .2 del plano, y la puerta de enlace de Docker queda en la .6, que nadie
usa. El encaminamiento es el mismo: sólo cambia la máscara de los enlaces.

### 4.2.4 El anfitrión como PC Profesor

El enunciado permite sustituir una de las cuatro subredes inferiores por el
anfitrión. Hemos preferido mantener los cuatro PCs y que el anfitrión haga de
**PC Profesor**, conectado a RA, como en el laboratorio real. Para conseguirlo:

- En la red `prof` (10.200.0.0/30), la puerta de enlace de Docker es
  10.200.0.2. Docker asigna esa dirección al puente `dk-prof` del anfitrión,
  así que el anfitrión queda en esa red con la dirección del PC Profesor, sin
  ningún contenedor adicional.
- En las demás redes, la opción `com.docker.network.bridge.inhibit_ipv4` hace
  que Docker **no** ponga dirección al puente. El anfitrión no forma parte de
  esas redes: para llegar a ellas tiene que pasar por RA, como cualquier otro
  equipo. Con versiones antiguas de Docker que no entienden esta opción, el
  script quita la dirección después de arrancar.
- El script añade al anfitrión una ruta hacia cada red del laboratorio a
  través de RA (10.200.0.1).

Si el anfitrión tuviera dirección en todas las redes, llegaría a cada equipo
directamente por el puente, sin atravesar ningún router. Las pruebas
funcionarían, pero no demostrarían nada sobre el encaminamiento.

Hay un efecto secundario. Docker sigue poniendo a cada contenedor una ruta
por defecto hacia la puerta de enlace de su red (10.100.0.254, 10.0.1.254...),
que ahora no existe. Por eso los routers borran esa ruta al arrancar (instala
la buena FRR), y el servidor y los PCs la sustituyen por la de su router.

### 4.2.5 Los nombres de las interfaces no importan

Docker nombra las interfaces de cada contenedor `eth0`, `eth1`, `eth2`, pero
el orden no tiene por qué coincidir con el del fichero Compose. En la salida
de las pruebas se ve que en RB la red `ab` es `eth2`, `bc` es `eth0` y `bd` es
`eth1`. Por eso el script nunca usa nombres de interfaz: las rutas de FRR
indican sólo la dirección del siguiente salto, y el kernel deduce la interfaz
de salida por la subred conectada.

## 4.3 Tablas de enrutamiento

La topología es un árbol con RB en el centro. Bastan 13 rutas estáticas:

| Router | Destino | Siguiente salto | Motivo |
|---|---|---|---|
| RA | 10.0.1.0/24 a 10.0.4.0/24 | 10.1.0.2 (RB) | Las cuatro redes de usuarios están detrás de RB |
| RA | 10.2.0.0/29 y 10.3.0.0/29 | 10.1.0.2 (RB) | Los enlaces RB-RC y RB-RD, también |
| RB | 10.0.1.0/24 | 10.2.0.2 (RC) | RED 1 está detrás de RC |
| RB | 10.0.2.0/24 | 10.2.0.2 (RC) | RED 2 está detrás de RC |
| RB | 10.0.3.0/24 | 10.3.0.2 (RD) | RED 3 está detrás de RD |
| RB | 10.0.4.0/24 | 10.3.0.2 (RD) | RED 4 está detrás de RD |
| RB | 0.0.0.0/0 | 10.1.0.1 (RA) | Servidores y PC Profesor, detrás de RA |
| RC | 0.0.0.0/0 | 10.2.0.1 (RB) | Todo lo que no es suyo, hacia RB |
| RD | 0.0.0.0/0 | 10.3.0.1 (RB) | Todo lo que no es suyo, hacia RB |

RC y RD sólo necesitan una ruta por defecto hacia el centro, y RB la suya
hacia RA, que tiene detrás los servidores y el PC Profesor. RB es el único que
tiene que conocer qué redes hay detrás de cada rama. RA, en cambio, no tiene
ruta por defecto, sino una ruta por cada red que está detrás de RB (apartado
4.3.3 explica por qué). Todo lo demás son redes directamente conectadas (`C`),
que el kernel conoce sin configurar nada.

Esta es la tabla real de RB, tal como la muestra FRR (`show ip route`) en el
plan de pruebas, sin la leyenda de códigos:

```
S>* 0.0.0.0/0 [1/0] via 10.1.0.1, eth0, weight 1, 00:02:21
S>* 10.0.1.0/24 [1/0] via 10.2.0.2, eth1, weight 1, 00:02:21
S>* 10.0.2.0/24 [1/0] via 10.2.0.2, eth1, weight 1, 00:02:21
S>* 10.0.3.0/24 [1/0] via 10.3.0.2, eth2, weight 1, 00:02:21
S>* 10.0.4.0/24 [1/0] via 10.3.0.2, eth2, weight 1, 00:02:21
C>* 10.1.0.0/29 is directly connected, eth0, 00:02:21
C>* 10.2.0.0/29 is directly connected, eth1, 00:02:21
C>* 10.3.0.0/29 is directly connected, eth2, 00:02:21
```

`[1/0]` es la distancia administrativa (1 para las estáticas) y la métrica.
La de RA:

```
S>* 10.0.1.0/24 [1/0] via 10.1.0.2, eth0, weight 1, 00:02:20
S>* 10.0.2.0/24 [1/0] via 10.1.0.2, eth0, weight 1, 00:02:20
S>* 10.0.3.0/24 [1/0] via 10.1.0.2, eth0, weight 1, 00:02:20
S>* 10.0.4.0/24 [1/0] via 10.1.0.2, eth0, weight 1, 00:02:20
C>* 10.1.0.0/29 is directly connected, eth0, 00:02:20
S>* 10.2.0.0/29 [1/0] via 10.1.0.2, eth0, weight 1, 00:02:20
S>* 10.3.0.0/29 [1/0] via 10.1.0.2, eth0, weight 1, 00:02:20
C>* 10.100.0.0/24 is directly connected, eth2, 00:02:20
C>* 10.200.0.0/30 is directly connected, eth1, 00:02:20
```

Las de RC y RD tienen una ruta por defecto hacia RB y sus tres redes
conectadas.

En el anfitrión, el script añade 8 rutas, una por red del laboratorio
(menos `prof`, que está conectada), todas `via 10.200.0.1`.

### 4.3.1 Recorrido de un paquete: del anfitrión a PC4

Un `ping 10.0.4.10` desde el anfitrión sigue este camino:

1. **Anfitrión.** Busca en su tabla: `10.0.4.0/24 via 10.200.0.1 dev dk-prof`.
   Pregunta por ARP la MAC de 10.200.0.1 en `dk-prof`, RA responde, y le envía
   el paquete.
2. **RA.** 10.0.4.10 no está en ninguna de sus redes. Usa la ruta
   `10.0.4.0/24 via 10.1.0.2` hacia RB por la red `ab`, y resta 1 al TTL.
3. **RB.** Encuentra `10.0.4.0/24 via 10.3.0.2` y lo envía a RD por `bd`.
4. **RD.** 10.0.4.0/24 está directamente conectada (`red4`). Pregunta por ARP
   la MAC de PC4 y le entrega el paquete.
5. **Respuesta.** PC4 responde a 10.200.0.2 por su puerta de enlace, RD. RD no
   conoce esa red y usa su ruta por defecto hacia RB. RB también usa la suya,
   hacia RA, y RA tiene 10.200.0.0/30 conectada y entrega al anfitrión.

Es exactamente lo que muestra el `traceroute` del plan de pruebas: RA, RB, RD
y PC4 (a la derecha se ha anotado cada salto).

```
[OK] anfitrion traceroute 10.0.4.10
       1  10.200.0.1  0.013 ms        RA
       2  10.1.0.2  0.013 ms          RB
       3  10.3.0.2  0.020 ms          RD
       4  10.0.4.10  0.025 ms         PC4
```

`traceroute` envía paquetes con TTL 1, 2, 3... Cada router que reduce el TTL
a 0 descarta el paquete y responde con un ICMP *time exceeded* desde la
dirección por la que le llegó. Así se descubre cada salto. El destino
responde con *port unreachable*, porque las sondas van a un puerto UDP
cerrado.

### 4.3.2 Recorrido de una petición web: de PC1 al servidor

`wget http://10.100.0.11:3000/` desde PC1 va así: PC1 → RC (su puerta de
enlace) → RB (ruta por defecto de RC) → RA (ruta por defecto de RB) → SRV (red
conectada de RA). La respuesta vuelve así: SRV → RA (su puerta de enlace) →
RB (`10.0.1.0/24 via 10.1.0.2` en RA) → RC (`10.0.1.0/24 via 10.2.0.2` en
RB) → PC1.

### 4.3.3 Por qué RA no tiene ruta por defecto

En la práctica 2, y en la primera versión de esta, RA tenía una ruta por
defecto hacia RB. Pero RB tiene la suya hacia RA, así que un paquete para un
destino que no es del laboratorio (por ejemplo, 8.8.8.8 desde PC1) iba de RB a
RA, de RA a RB, y así hasta agotar el TTL: un bucle de encaminamiento. Lo
vimos con `traceroute -n 8.8.8.8` desde PC1, donde 10.2.0.1 (RB) y 10.1.0.1
(RA) se alternaban hasta el final.

Por eso RA tiene una ruta concreta por cada red que está detrás de RB y
ninguna por defecto. Con un destino de fuera del laboratorio, RA no encuentra
ruta, descarta el paquete y responde con ICMP *destination unreachable*, que
`traceroute` marca con `!N`. Es la prueba 4 del plan de pruebas:

```
[OK] pc1       traceroute 8.8.8.8: RA responde 'red inalcanzable' (sin bucle)
       1  10.0.1.1  0.004 ms
       2  10.2.0.1  0.001 ms
       3  10.1.0.1  0.001 ms !N
```

## 4.4 El script `despliegue.py`: estructura general

Es un programa de Python 3 de unas 570 líneas, con estas partes:

1. **Constantes y plan de numeración**: imágenes, `REDES` y `CONTENEDORES`.
2. **Utilidades**: ejecutar órdenes, `docker compose` y `docker exec`.
3. **Plantillas** de los ficheros que se generan: `frr.conf`, `arranque.sh`,
   `Dockerfile` y `fluent.conf`.
4. **Generación** del `docker-compose.yml` a partir del plan de numeración.
5. **Configuración del anfitrión** como PC Profesor.
6. **Órdenes**: `generar`, `crear`, `probar`, `estado`, `logs`, `consola` y
   `destruir`.

La idea central es que **el plan de numeración está una sola vez en el
código**. Todo lo demás se deriva de él: el Compose, las rutas de FRR, las
rutas del anfitrión y las pruebas. Para cambiar una dirección basta con
cambiarla en `REDES` o en `CONTENEDORES` y ejecutar `generar`.

### 4.4.1 Constantes y plan de numeración

```python
AQUI = Path(__file__).resolve().parent
COMPOSE = AQUI / "docker-compose.yml"
PROYECTO = "lab3103"

IMG_FRR = "frrouting/frr:v8.4.1"
IMG_PC = "alpine:3.20"
IMG_FLUENTD = "fluent/fluentd:v1.19-2"
IMG_SERVIDOR = "lab3103-servidor"
```

`AQUI` es la carpeta del script. Todas las rutas son relativas a ella, así que
el script funciona se lance desde donde se lance. Las imágenes van con una
versión fija y no con `latest`: así el despliegue es reproducible y no cambia
cuando se publica una versión nueva.

```python
REDES = {
    "srv":  ("10.100.0.0/24", "Red de servidores",       "10.100.0.254"),
    "prof": ("10.200.0.0/30", "PC Profesor (anfitrión)", "10.200.0.2"),
    "ab":   ("10.1.0.0/29",   "Enlace RA-RB",            "10.1.0.6"),
    ...
}
```

Cada red tiene su subred, una descripción y la puerta de enlace de Docker, que
es la «dirección del anfitrión» en esa red.

```python
CONTENEDORES = {
    # RA es el borde del laboratorio: rutas concretas hacia RB, sin ruta por
    # defecto (con una por defecto hacia RB, como RB tiene la suya hacia RA, un
    # destino de fuera del laboratorio rebotaría entre los dos hasta agotar el TTL)
    "ra": ("router", {"srv": "10.100.0.1", "ab": "10.1.0.1", "prof": "10.200.0.1"},
           [("10.0.1.0/24", "10.1.0.2"), ("10.0.2.0/24", "10.1.0.2"),
            ("10.0.3.0/24", "10.1.0.2"), ("10.0.4.0/24", "10.1.0.2"),
            ("10.2.0.0/29", "10.1.0.2"), ("10.3.0.0/29", "10.1.0.2")]),
    "rb": ("router", {"ab": "10.1.0.2", "bc": "10.2.0.1", "bd": "10.3.0.1"},
           [("0.0.0.0/0", "10.1.0.1"),
            ("10.0.1.0/24", "10.2.0.2"), ("10.0.2.0/24", "10.2.0.2"),
            ("10.0.3.0/24", "10.3.0.2"), ("10.0.4.0/24", "10.3.0.2")]),
    ...
    "srv": ("servidor", {"srv": "10.100.0.11"}, "10.100.0.1"),
    "pc1": ("pc", {"red1": "10.0.1.10"}, "10.0.1.1"),
    ...
}
WEB = "http://10.100.0.11:3000/"
TODAS_LAS_IPS = [ip for _, ips, _ in CONTENEDORES.values() for ip in ips.values()] + [ANFITRION]
```

Cada contenedor tiene su papel, sus direcciones en cada red y un tercer campo
que depende del papel: la lista de rutas estáticas en los routers, o la
puerta de enlace en el servidor y los PCs. `TODAS_LAS_IPS` reúne las 17
direcciones de los contenedores más la del anfitrión (18). Las pruebas hacen
ping a todas ellas desde cada contenedor.

### 4.4.2 Utilidades

```python
def sh(cmd, check=True, capture=False, timeout=None):
    log.debug("$ %s", " ".join(map(str, cmd)))
    r = subprocess.run([str(c) for c in cmd], text=True, capture_output=capture,
                       timeout=timeout)
    if check and r.returncode != 0:
        ...
        raise RuntimeError(f"falló: {' '.join(map(str, cmd))}\n{detalle}")
    return r

def compose(*args, check=True, capture=False):
    return sh(["docker", "compose", "-p", PROYECTO, "-f", COMPOSE, *args], ...)

def dexec(contenedor, orden, timeout=120):
    try:
        return sh(["docker", "exec", contenedor, "sh", "-c", orden],
                  check=False, capture=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess([], 124, "", "timeout")
```

- `sh` ejecuta una orden **sin pasar por una shell**: los argumentos van en
  una lista. Así no hay problemas de comillas ni de inyección. Con `-v`
  (`--verbose`) muestra cada orden antes de ejecutarla. Si la orden falla y
  `check` es verdadero, lanza una excepción con el error, que `main` muestra
  de forma legible.
- `compose` añade siempre el nombre del proyecto (`-p lab3103`) y el fichero
  (`-f`), para que funcione desde cualquier carpeta.
- `dexec` ejecuta una orden dentro de un contenedor con `docker exec`. Si
  tarda demasiado, devuelve el código 124 (el mismo que usa `timeout`) en vez
  de colgar el script.
- `root()` exige ejecutar como root, y `puente(red)` da el nombre del puente
  de cada red (`dk-<red>`).


## 4.5 Los ficheros que genera el script

`sudo ./despliegue.py generar` (y también `crear`, que lo llama) escribe estos
ficheros:

```
>>> Generando docker-compose.yml y la configuración de los contenedores
INFO: routers/ra/frr.conf: 1 rutas estáticas
INFO: routers/rb/frr.conf: 5 rutas estáticas
INFO: routers/rc/frr.conf: 1 rutas estáticas
INFO: routers/rd/frr.conf: 1 rutas estáticas
>>> Generado docker-compose.yml: 10 contenedores y 9 redes
```

### 4.5.1 `docker-compose.yml`

La función `generar_compose()` construye un diccionario de Python con la
estructura del fichero, y `cmd_generar()` lo escribe en YAML con PyYAML. Se
genera, no se escribe a mano: así no puede haber una dirección distinta en el
Compose y en las rutas. El fichero empieza con un aviso de que no debe
editarse a mano.

Detalle de implementación: PyYAML, cuando un mismo objeto aparece varias
veces (por ejemplo, el bloque `depends_on` de todos los routers), escribe
anclas y referencias (`&id001` y `*id001`). Es YAML válido, pero difícil de
leer. Por eso se usa un *dumper* propio, `SinAnclas`, que las desactiva
(`ignore_aliases`).

**Servicio `fluentd`:**

```yaml
  fluentd:
    image: fluent/fluentd:v1.19-2
    container_name: fluentd
    ports:
    - 127.0.0.1:24224:24224
    - 127.0.0.1:24224:24224/udp
    volumes:
    - ./fluentd/fluent.conf:/fluentd/etc/fluent.conf:ro
    - ./logs:/fluentd/log
    healthcheck:
      test: [CMD, ruby, -rsocket, -e, "TCPSocket.new('127.0.0.1', 24224).close"]
      interval: 2s
      timeout: 2s
      retries: 30
    restart: unless-stopped
```

| Clave | Significado |
|---|---|
| `ports: 127.0.0.1:24224:24224` | Publica el puerto 24224 de fluentd **sólo** en el *loopback* del anfitrión. Ahí es donde se conecta el demonio de Docker para enviar los registros. No queda expuesto a la red. |
| `volumes` | Monta la configuración (solo lectura, `:ro`) y la carpeta `logs/` del anfitrión en `/fluentd/log`, donde fluentd escribe. Los datos quedan en el anfitrión aunque se borre el contenedor. |
| `healthcheck` | Cada 2 s intenta abrir una conexión TCP al puerto 24224 dentro del contenedor. Si lo consigue, fluentd está «sano». Se usa Ruby porque la imagen de fluentd es Debian con Ruby, pero no trae `nc` ni `curl`. |
| `restart: unless-stopped` | Docker vuelve a arrancarlo si se cae, salvo que lo paremos nosotros. |

fluentd no declara redes, así que Compose lo conecta a la red por defecto del
proyecto, `lab3103_default`. No necesita estar en el laboratorio: los
registros no viajan por las redes de los contenedores, sino del demonio de
Docker al puerto publicado.

**Un router (RA):**

```yaml
  ra:
    container_name: ra
    hostname: ra
    networks:
      srv:  {ipv4_address: 10.100.0.1}
      ab:   {ipv4_address: 10.1.0.1}
      prof: {ipv4_address: 10.200.0.1}
    restart: unless-stopped
    image: frrouting/frr:v8.4.1
    cap_add: [NET_ADMIN, NET_RAW, SYS_ADMIN]
    sysctls:
      net.ipv4.ip_forward: 1
      net.ipv4.conf.all.rp_filter: 0
      net.ipv4.conf.default.rp_filter: 0
    volumes:
    - ./routers/ra/frr.conf:/etc/frr/frr.conf
    - ./routers/vtysh.conf:/etc/frr/vtysh.conf:ro
    - ./routers/arranque.sh:/arranque.sh:ro
    entrypoint: [/sbin/tini, --, /bin/sh, /arranque.sh]
    depends_on:
      fluentd: {condition: service_healthy}
    logging:
      driver: fluentd
      options:
        fluentd-address: 127.0.0.1:24224
        fluentd-async: 'true'
        tag: frr.ra
```

(En el fichero real cada clave va en su propia línea. Aquí se ha compactado
con la notación `{...}` de YAML para que ocupe menos.)

| Clave | Significado |
|---|---|
| `networks` con `ipv4_address` | Conecta RA a tres redes con direcciones fijas, las del plan. Sin `ipv4_address`, Docker asignaría la primera libre. |
| `cap_add: NET_ADMIN` | Permite cambiar rutas e interfaces: zebra escribe en la tabla de rutas del kernel. |
| `cap_add: NET_RAW` | Permite *sockets* crudos: `ping` y `traceroute`. |
| `cap_add: SYS_ADMIN` | Algunas operaciones de FRR la necesitan, por ejemplo las de zebra con namespaces de red. Es más acotado que ejecutar el contenedor como `privileged`, que concede todas las capacidades. |
| `net.ipv4.ip_forward: 1` | Activa el reenvío IP dentro del contenedor: es lo que lo convierte en router. |
| `rp_filter: 0` | Desactiva el filtro de camino inverso. En modo estricto, el kernel descarta los paquetes que llegan por una interfaz distinta de la que usaría para responder al origen. Se desactiva para que no descarte tráfico durante el arranque, antes de que FRR instale las rutas, ni si hubiera caminos asimétricos. |
| `volumes` | Monta el `frr.conf` de este router, la configuración de `vtysh` y el script de arranque. |
| `entrypoint` | Sustituye el arranque de la imagen por el nuestro (apartado 4.5.2). Se mantiene `tini` como PID 1: recoge los procesos zombis y reenvía las señales, de modo que `docker stop` para el contenedor limpiamente. |
| `depends_on` con `service_healthy` | Compose no crea el router hasta que fluentd está sano, para no perder sus primeros registros. |
| `logging` | Todo lo que el router escribe en su salida estándar va a fluentd con la etiqueta `frr.ra` (apartado 4.7). |

**El servidor:**

```yaml
  srv:
    networks:
      srv: {ipv4_address: 10.100.0.11}
    build: ./servidor
    image: lab3103-servidor
    cap_add: [NET_ADMIN]
    environment:
      PASARELA: 10.100.0.1
    depends_on:
      fluentd: {condition: service_healthy}
    logging:
      driver: fluentd
      options: {fluentd-address: 127.0.0.1:24224, fluentd-async: 'true', tag: web.srv}
```

`build` indica que la imagen se construye desde `servidor/Dockerfile`, e
`image` le da nombre (`lab3103-servidor`) para poder reutilizarla.
`PASARELA` es una variable de entorno que el servidor usa al arrancar para
poner su ruta por defecto. Por eso necesita `NET_ADMIN`. Sus registros
también van a fluentd, con la etiqueta `web.srv`.

**Un PC:**

```yaml
  pc1:
    networks:
      red1: {ipv4_address: 10.0.1.10}
    image: alpine:3.20
    cap_add: [NET_ADMIN, NET_RAW]
    command: [sh, -c, ip route replace default via 10.0.1.1 && exec sleep infinity]
```

Los PCs usan Alpine, una distribución de unos pocos MB. Su `busybox` ya trae
`ip`, `ping`, `traceroute` y `wget`, así que no hace falta construir ninguna
imagen. La orden de arranque sustituye la ruta por defecto que pone Docker
por la de su router. Después, `exec sleep infinity` mantiene vivo el
contenedor: un contenedor termina cuando termina su proceso principal.

**Una red:**

```yaml
networks:
  ab:
    name: lab3103-ab
    driver: bridge
    driver_opts:
      com.docker.network.bridge.name: dk-ab
      com.docker.network.bridge.inhibit_ipv4: 'true'
      com.docker.network.bridge.gateway_mode_ipv4: nat-unprotected
    ipam:
      config:
      - subnet: 10.1.0.0/29
        gateway: 10.1.0.6
    labels:
      descripcion: Enlace RA-RB
```

| Clave | Significado |
|---|---|
| `name` | Nombre de la red en Docker (`docker network ls`) |
| `com.docker.network.bridge.name` | Nombre del puente en el anfitrión. Sin esta opción sería `br-<id>`. Con `dk-ab` se reconoce en `ip link` o en `tcpdump -i dk-ab`. |
| `com.docker.network.bridge.inhibit_ipv4` | El puente no recibe la dirección de la puerta de enlace: el anfitrión no está en esta red (apartado 4.2.4). La red `prof` no lleva esta opción. |
| `com.docker.network.bridge.gateway_mode_ipv4: nat-unprotected` | Desactiva la protección que añade Docker 28 (se explica abajo). Va en todas las redes. |
| `ipam.config` | Subred y puerta de enlace de la red |
| `labels` | Descripción, visible con `docker network inspect` |

**La protección de Docker 28 y `nat-unprotected`.** Desde la versión 28, Docker
añade en la tabla `raw` de iptables una regla por contenedor del tipo
`-d 10.2.0.1 ! -i dk-bc -j DROP`: descarta los paquetes dirigidos a la
dirección de un contenedor que no llegan por el puente de su red. Protege los
contenedores de equipos de otras redes, pero aquí rompe el encaminamiento,
porque eso es justo lo que hacen los routers. Por ejemplo, un ping de RA a
10.2.0.1 (RB en el enlace con RC) llega a RB por el enlace RA-RB, es decir, por
`dk-ab`, y como `br_netfilter` hace pasar por iptables las tramas de los
puentes, la regla lo descartaba. Con la opción `nat-unprotected` Docker no pone
esas reglas en la red. Docker 28.0 y 28.1 ponen las reglas pero aún no admiten
la opción: sólo en ese caso, el script desactiva `bridge-nf-call-iptables`
hasta destruir la red (apartado 4.6.2).

### 4.5.2 Los routers: `frr.conf`, `vtysh.conf` y `arranque.sh`

`routers/rb/frr.conf`, generado a partir de la plantilla `FRR_CONF` con las
rutas de RB:

```
! /etc/frr/frr.conf de RB - generado por despliegue.py
frr defaults traditional
hostname RB
service integrated-vtysh-config
log file /var/log/frr/frr.log informational
log timestamp precision 3
!
ip route 0.0.0.0/0 10.1.0.1
ip route 10.0.1.0/24 10.2.0.2
ip route 10.0.2.0/24 10.2.0.2
ip route 10.0.3.0/24 10.3.0.2
ip route 10.0.4.0/24 10.3.0.2
!
line vty
!
```

| Línea | Significado |
|---|---|
| `!` | Comentario |
| `frr defaults traditional` | Valores por defecto «tradicionales», los de un router clásico |
| `hostname RB` | Nombre del router. En la práctica no tiene efecto: FRR usa el nombre del contenedor, que pone Docker (`hostname: rb`), y el prompt de `vtysh` es `rb#` |
| `service integrated-vtysh-config` | Toda la configuración está en este único fichero, y no en uno por demonio |
| `log file /var/log/frr/frr.log informational` | Los demonios escriben su registro en ese fichero, con nivel *informational* o más grave |
| `log timestamp precision 3` | Marca de tiempo con milisegundos |
| `ip route <destino> <siguiente salto>` | Una ruta estática, de la que se encarga `staticd` |
| `line vty` | Sección de las terminales virtuales; vacía, con los valores por defecto |

`routers/vtysh.conf` contiene sólo `service integrated-vtysh-config`, para que
`vtysh` también use el fichero integrado.

> En una versión anterior se activaba también `log commands`, que registra
> cada orden de `vtysh`. Se quitó porque el script de arranque consulta
> `vtysh` repetidamente y llenaba el registro de ruido.

**Por qué hace falta un script de arranque.** La imagen de FRR arranca con
`/usr/lib/frr/docker-start`, que lanza `watchfrr`, y `watchfrr` lanza los
demonios activados en `/etc/frr/daemons`. Aquí son sólo zebra y staticd, que
FRR arranca siempre. Pero eso no basta en esta práctica:

- Docker ha puesto una ruta por defecto hacia la puerta de enlace de la
  primera red, que no existe. Esa ruta del kernel competiría con la de FRR.
- Los demonios escriben su registro en un fichero, no en la salida estándar
  del contenedor, que es lo único que ve el logging driver.

`routers/arranque.sh`:

```sh
#!/bin/sh
ip route del default 2>/dev/null
mkdir -p /var/log/frr
touch /var/log/frr/frr.log
chown -R frr:frr /var/log/frr
/usr/lib/frr/docker-start &
for i in $(seq 1 30); do
    vtysh -c "show version" >/dev/null 2>&1 && break
    sleep 1
done
vtysh -b
exec tail -n +1 -F /var/log/frr/frr.log
```

Línea a línea:

1. `ip route del default`: borra la ruta por defecto de Docker. La ruta por
   defecto del router la pondrá FRR desde `frr.conf`.
2. `mkdir`, `touch` y `chown`: crean el fichero de registro y se lo dan al
   usuario `frr`, con el que se ejecutan los demonios. Así pueden escribir en
   él desde el primer momento.
3. `/usr/lib/frr/docker-start &`: arranca FRR (watchfrr, zebra y staticd). Va
   en segundo plano (`&`) porque `docker-start` no termina nunca: se queda
   vigilando los demonios.
4. Bucle de espera: hasta 30 s, hasta que `vtysh` consigue hablar con los
   demonios (`show version` responde).
5. `vtysh -b` (*boot*): lee `frr.conf` y aplica la configuración a los
   demonios ya en marcha. Con eso staticd instala las rutas estáticas y zebra
   las escribe en el kernel. En el registro de fluentd se ve como una nueva
   lectura de la configuración («Configuration Read») de zebra y staticd
   (apartado 4.7.2).
6. `exec tail -n +1 -F /var/log/frr/frr.log`: el proceso del script se
   sustituye (`exec`) por un `tail` que vuelca el registro de FRR a la salida
   estándar, desde la primera línea (`-n +1`) y siguiendo el fichero aunque
   se rote (`-F`). Así, todo lo que escribe FRR llega al logging driver y, de
   ahí, a fluentd. Además, ese `tail` es el proceso que mantiene vivo el
   contenedor.

### 4.5.3 `servidor/Dockerfile`

```dockerfile
FROM node:22-alpine
RUN apk add --no-cache git
RUN git clone --depth 1 https://github.com/gisai/SSR-master-server.git /opt/ssr-master-server \
 && cd /opt/ssr-master-server \
 && npm install --omit=dev --no-audit --no-fund \
 && mkdir -p public/logs
WORKDIR /opt/ssr-master-server
EXPOSE 3000
CMD ["sh", "-c", "ip route replace default via $PASARELA && exec node app.js"]
```

| Instrucción | Significado |
|---|---|
| `FROM node:22-alpine` | Imagen base oficial de Node.js 22 sobre Alpine (pequeña) |
| `RUN apk add --no-cache git` | Instala git, que la imagen no trae, sin guardar la caché de paquetes |
| `RUN git clone ... && npm install ...` | Descarga el servidor e instala sus dependencias **al construir la imagen**. Va en un único `RUN` para que sea una sola capa. |
| `WORKDIR` | Directorio de trabajo del contenedor |
| `EXPOSE 3000` | Documenta el puerto del servicio (no publica nada) |
| `CMD [...]` | Al arrancar, pone la ruta por defecto hacia RA (la variable `PASARELA`) y sustituye la shell por `node app.js`. Se usa `sh -c` para que se expanda `$PASARELA`. El `exec` hace que node sea el proceso principal y reciba las señales de `docker stop`. |

Es el mismo servidor de la parte 1, como permite el enunciado. Aquí también
se lanza con `node app.js` y no con `npm start`, por el `EADDRINUSE`. La
diferencia con LXC es el momento de la instalación: en LXC se instala dentro
de un contenedor ya en marcha; en Docker, al construir la imagen, y el
contenedor nace con todo listo.

### 4.5.4 `fluentd/fluent.conf`

```
<source>
  @type forward
  port 24224
  bind 0.0.0.0
</source>

<match frr.**>
  @type file
  path /fluentd/log/frr/${tag[1]}
  append true
  <buffer tag,time>
    @type file
    path /fluentd/log/buffer/frr
    timekey 1d
    timekey_wait 10s
    flush_mode interval
    flush_interval 5s
  </buffer>
</match>

<match web.**>
  ... igual, con path /fluentd/log/web/${tag[1]} ...
</match>
```

| Directiva | Significado |
|---|---|
| `<source> @type forward` | Escucha el protocolo *forward* (el del logging driver de Docker) en el puerto 24224 de todas las interfaces del contenedor |
| `<match frr.**>` | Se aplica a las etiquetas que empiezan por `frr.`: `frr.ra`, `frr.rb`... |
| `@type file` | Escribe los registros en ficheros |
| `path /fluentd/log/frr/${tag[1]}` | `${tag[1]}` es la segunda parte de la etiqueta (`ra`, `rb`...): un fichero por router |
| `append true` | Añade al fichero existente en vez de crear uno nuevo en cada volcado |
| `<buffer tag,time>` | Agrupa los registros por etiqueta y por tiempo. Son las claves que se pueden usar en `path`. |
| `@type file` y `path` del buffer | El buffer se guarda en disco, en una carpeta propia |
| `timekey 1d` | Un fichero por día. fluentd añade la fecha y la extensión: `ra.20261130.log`. |
| `timekey_wait 10s` | Espera 10 s tras el cambio de día por si llegan registros con retraso |
| `flush_mode interval` y `flush_interval 5s` | Escribe en disco cada 5 s |

> **Problema encontrado.** En la primera versión el buffer no tenía `path`.
> fluentd lo deduce del `path` de la salida, pero sin sustituir `${tag[1]}`, y
> creaba una carpeta llamada literalmente `${tag[1]}`. Se resolvió dando a
> cada buffer una ruta fija.

## 4.6 Configuración del anfitrión y órdenes del script

### 4.6.1 `comprobar_anfitrion`

```python
def comprobar_anfitrion():
    for linea in sh(["ip", "-o", "-4", "addr"], capture=True).stdout.splitlines():
        campos = linea.split()
        if f"{ANFITRION}/" in linea and campos[1] != puente("prof"):
            sys.exit(f"{ANFITRION} ya está en {campos[1]} (¿red de la práctica 2?). "
                     "Elimínela antes: cd 2_Practica/2_Parte/codigo && sudo ./despliegue.py destruir")
    # LXC (parte 1) usa 10.0.3.0/24 en lxcbr0, la misma subred que la RED 3: la
    # ruta del laboratorio sustituiría a la de LXC y la de LXC taparía la RED 3
    rutas = sh(["ip", "-o", "-4", "route", "show", REDES["red3"][0]], capture=True).stdout
    if " dev lxcbr0 " in rutas:
        sys.exit("LXC (parte 1) usa 10.0.3.0/24, la subred de la RED 3. Destruya los "
                 "contenedores y pare su red antes: sudo systemctl stop lxc-net")
```

Antes de desplegar hace dos comprobaciones:

- Que la dirección del PC Profesor (10.200.0.2) no esté ya en otra interfaz.
  Eso pasa si sigue desplegada la red de la práctica 2, que usa la misma
  dirección en el puente de KVM. Si estuviera, Docker no podría crear la red
  `prof` o el tráfico iría a la red equivocada.
- Que no esté en marcha la red de LXC de la parte 1, que usa 10.0.3.0/24, la
  subred de la RED 3. Si lo estuviera, la ruta del laboratorio hacia la RED 3
  sustituiría a la de `lxcbr0` (y LXC perdería la suya), o la de LXC taparía
  la RED 3.

### 4.6.2 `configurar_anfitrion` y `limpiar_anfitrion`

```python
def configurar_anfitrion():
    info("Configurando el anfitrión como PC Profesor (10.200.0.2) con rutas vía RA")
    for red, (subred, _, anfitrion) in REDES.items():
        if red == "prof":
            continue
        # Docker < 25 ignora inhibit_ipv4: se quita aquí la dirección del anfitrión
        r = sh(["ip", "-o", "-4", "addr", "show", "dev", puente(red)], check=False, capture=True)
        if anfitrion in r.stdout:
            sh(["ip", "addr", "del", f"{anfitrion}/{ipaddress.ip_network(subred).prefixlen}",
                "dev", puente(red)], check=False)
            log.info("quitada %s de %s", anfitrion, puente(red))
        sh(["ip", "route", "replace", subred, "via", PASARELA_ANFITRION])
        log.info("ruta %-14s via %s", subred, PASARELA_ANFITRION)
    # Docker 28.0 y 28.1 ponen las reglas raw pero no admiten nat-unprotected:
    # sólo entonces se deja que el tráfico de los puentes no pase por iptables
    # (y se restaura al destruir)
    raw = sh(["iptables", "-t", "raw", "-S", "PREROUTING"], check=False, capture=True).stdout
    if any(f"! -i {puente(r)} " in raw for r in REDES) and BRIDGE_NF.exists():
        if not BRIDGE_NF_ORIGINAL.exists():
            BRIDGE_NF_ORIGINAL.write_text(BRIDGE_NF.read_text())
        BRIDGE_NF.write_text("0\n")
        log.warning("Docker filtra el tráfico entre redes de los routers y no admite "
                    "nat-unprotected: bridge-nf-call-iptables=0 hasta destruir")


def limpiar_anfitrion():
    for red, (subred, _, _) in REDES.items():
        if red != "prof":
            sh(["ip", "route", "del", subred, "via", PASARELA_ANFITRION],
               check=False, capture=True)
    if BRIDGE_NF_ORIGINAL.exists():
        BRIDGE_NF.write_text(BRIDGE_NF_ORIGINAL.read_text())
        BRIDGE_NF_ORIGINAL.unlink()
```

Para cada red del laboratorio, salvo `prof`:

1. Si el puente tiene la dirección del anfitrión, la quita. Ocurre con
   versiones de Docker que ignoran `inhibit_ipv4`. Con las actuales no hace
   nada.
2. Añade la ruta `ip route replace <subred> via 10.200.0.1`. `replace` crea la
   ruta o la sustituye si ya existe, así que se puede repetir sin error.

Después mira si Docker ha puesto las reglas de la tabla `raw` del apartado
4.5.1 (`! -i dk-...`). Con Docker 28.2 o posterior no las pone, porque las
redes llevan `nat-unprotected`, y no hace nada más. Con Docker 28.0 y 28.1, que
ponen las reglas pero no admiten esa opción, guarda el valor de
`bridge-nf-call-iptables` en `.bridge-nf-original` y lo pone a 0: así las
tramas de los puentes no pasan por iptables y las reglas no las descartan.
`limpiar_anfitrion` borra las 8 rutas al destruir la red y, si se cambió,
restaura el valor original de `bridge-nf-call-iptables`.

### 4.6.3 `crear`

```python
def cmd_crear(args):
    root()
    comprobar_anfitrion()
    cmd_generar()
    if args.sin_construir:
        compose("up", "-d", "--no-build", "--remove-orphans")
    else:
        compose("up", "-d", "--build", "--remove-orphans")
    configurar_anfitrion()
    esperar(args.espera)
    cmd_estado(args)
```

`docker compose up -d --build` construye la imagen del servidor si hace falta
y crea todas las redes y contenedores en segundo plano (`-d`).
`--remove-orphans` borra los contenedores del proyecto que ya no estén en el
fichero. `--sin-construir` reutiliza la imagen ya construida: es útil sin
acceso a Internet, porque construirla requiere GitHub y npm. `--espera` fija el
tiempo máximo de espera (120 s por defecto).

`esperar` comprueba cada 2 s qué contenedores están listos, hasta que lo
estén todos o se agote el tiempo:

| Papel | Condición de «listo» |
|---|---|
| Router | Tiene alguna ruta de FRR en el kernel (`proto 196` o `proto static`): FRR ya ha aplicado `frr.conf`. No vale buscar la ruta por defecto, porque RA no tiene |
| Servidor | Responde a `wget http://127.0.0.1:3000/` desde dentro |
| PC | Tiene `default via` (ha ejecutado su orden de arranque) |

Así, al terminar `crear`, la red está de verdad operativa y se puede lanzar
`probar` inmediatamente.

### 4.6.4 Secuencia completa del despliegue

1. Se comprueba que 10.200.0.2 está libre y que LXC no usa 10.0.3.0/24, y se
   generan los ficheros.
2. Compose crea las 9 redes del laboratorio, cada una con su puente `dk-*`
   (`dk-prof` recibe la dirección 10.200.0.2), y la red por defecto
   `lab3103_default`, donde va fluentd.
3. Compose construye (si hace falta) la imagen `lab3103-servidor`.
4. Arranca `fluentd`. Los routers y el servidor esperan a su *healthcheck*.
5. fluentd ya acepta conexiones. Arrancan los routers, que borran la ruta de
   Docker, arrancan FRR y aplican sus rutas, y el servidor, que pone su ruta y
   lanza node. Sus registros empiezan a llegar a fluentd. Los PCs (que no
   dependen de fluentd) arrancan en paralelo y ponen su ruta.
6. El script quita las direcciones sobrantes del anfitrión (si las hay) y le
   añade las 8 rutas vía RA (y, sólo con Docker 28.0 o 28.1, desactiva
   `bridge-nf-call-iptables`).
7. `esperar` confirma que todo está listo y `estado` lo muestra.

### 4.6.5 `estado`, `consola`, `logs` y `destruir`

- **`estado`**: tabla con cada contenedor, su estado (`docker inspect -f
  {{.State.Status}}`), su papel y sus direcciones.
- **`consola <c>`**: abre `vtysh` en un router o `sh` en cualquier otro
  contenedor. Usa `os.execvp`, que sustituye el proceso de Python por
  `docker exec -it`, para que la terminal interactiva funcione bien.
- **`logs [-n N]`**: muestra los últimos N registros de cada router guardados
  por fluentd (apartado 4.7.2).
- **`destruir`**: `docker compose down -v --remove-orphans` para y borra los
  contenedores y las redes, y se borran las rutas del anfitrión. La carpeta
  `logs/` se conserva.

### 4.6.6 `main`: la línea de órdenes

`main` usa `argparse` con subórdenes: cada una tiene su ayuda (`./despliegue.py
crear -h`) y sus opciones. `-v` activa el nivel DEBUG del registro, que
muestra cada orden ejecutada. Los errores esperables (`RuntimeError` de `sh`,
tiempos agotados) se muestran en una línea, sin la traza de Python, y el
script termina con código 1.

## 4.7 La recogida de datos con fluentd

### 4.7.1 El camino de un registro

Así llega una línea del registro de zebra, en RA, hasta el disco del
anfitrión:

```
zebra (en RA) ──escribe──> /var/log/frr/frr.log (dentro de RA)
                                     │  tail -F (arranque.sh)
                                     v
                           salida estándar del contenedor RA
                                     │  logging driver "fluentd" (demonio de Docker)
                                     v
                 127.0.0.1:24224 en el anfitrión ──> puerto publicado del contenedor fluentd
                                     │  <source forward>, etiqueta frr.ra
                                     v
                 <match frr.**> ──> buffer (5 s) ──> /fluentd/log/frr/ra.<fecha>.log
                                     │  volumen ./logs:/fluentd/log
                                     v
                 3_Practica/2_Parte/codigo/logs/frr/ra.20261130.log (anfitrión)
```

Hay que fijarse en quién envía los registros: el **demonio de Docker**, que se
ejecuta en el anfitrión, y no el contenedor. Por eso la dirección de fluentd
es `127.0.0.1:24224` (el *loopback* del anfitrión, donde está publicado el
puerto), aunque el router no tenga ninguna ruta hacia fluentd.

Cada línea del fichero tiene tres campos separados por tabuladores: la hora,
la etiqueta y el registro en JSON. El registro lleva los campos que añade
Docker. Este es el aspecto de una línea (esquema, con el identificador
abreviado):

```
2026-11-30T16:44:04+00:00  frr.ra  {"container_id":"3f2a...","container_name":"/ra","source":"stdout","log":"2026/11/30 16:44:04 WATCHFRR: [KWE5Q-QNGFC] all daemons up, doing startup-complete notify"}
```

### 4.7.2 La orden `logs`

`logs` lee los ficheros `logs/frr/*.log`, separa cada línea en sus tres
campos, decodifica el JSON y muestra sólo la etiqueta y el campo `log`:

```
$ sudo ./despliegue.py logs -n 15
== logs/frr/ra.20261130.log: 17 registros; últimos 15:
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [T83RR-8SM5G] watchfrr 8.4.1_git starting: vty@0
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [ZCJ3S-SPH5S] zebra state -> down : initial connection attempt failed
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [ZCJ3S-SPH5S] staticd state -> down : initial connection attempt failed
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [YFT0P-5Q5YX] Forked background command [pid 19]: /usr/lib/frr/watchfrr.sh restart all
  frr.ra  /usr/lib/frr/frrcommon.sh: line 211: kill: `': not a pid or valid job spec
  frr.ra  Cannot stop zebra: pid file not found
  frr.ra  2026/11/30 16:44:04 ZEBRA: [NNACN-54BDA][EC 4043309110] Disabling MPLS support (no kernel support)
  frr.ra  2026/11/30 16:44:04.437 ZEBRA: [VTVCM-Y2NW3] Configuration Read in Took: 00:00:00
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [QDG3Y-BY5TN] zebra state -> up : connect succeeded
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [QDG3Y-BY5TN] staticd state -> up : connect succeeded
  frr.ra  2026/11/30 16:44:04 WATCHFRR: [KWE5Q-QNGFC] all daemons up, doing startup-complete notify
  frr.ra  2026/11/30 16:44:04.442 ZEBRA: [V98V0-MTWPF] client 17 says hello and bids fair to announce only static routes vrf=0
  frr.ra  2026/11/30 16:44:04.471 ZEBRA: [VTVCM-Y2NW3] Configuration Read in Took: 00:00:00
  frr.ra  2026/11/30 16:44:04.471 STATIC: [VTVCM-Y2NW3] Configuration Read in Took: 00:00:00
```

Este registro cuenta el arranque de FRR en RA:

- watchfrr arranca y todavía no encuentra los demonios (`initial connection
  attempt failed`), así que los lanza (`watchfrr.sh restart all`). Las dos
  líneas siguientes son avisos inofensivos: intenta parar un zebra que aún no
  existía.
- zebra desactiva MPLS, porque el kernel del contenedor no lo ofrece, y lee
  su configuración.
- watchfrr ve los dos demonios en marcha (`state -> up`, `all daemons up`).
- staticd se conecta a zebra para anunciarle rutas estáticas (`client 17
  says hello ... static routes`).
- A las 16:44:04.471, zebra y staticd vuelven a leer la configuración: es el
  `vtysh -b` del script de arranque, que aplica las rutas.

El fichero tiene 17 registros porque conserva también líneas de un despliegue
anterior (`append true`, y la carpeta `logs/` no se borra).

### 4.7.3 Por qué los routers esperan a fluentd

En las primeras pruebas, fluentd sólo guardaba 2 o 3 líneas por router. El
motivo: todos los contenedores arrancaban a la vez, y los routers escribían
sus primeras líneas (las más interesantes, las del arranque) antes de que
fluentd aceptara conexiones. Con `fluentd-async: true`, Docker no bloquea el
contenedor si fluentd no está disponible: guarda los registros en memoria y
reintenta. Aun así, se perdían. La solución fue el `healthcheck` de fluentd
junto con `depends_on: condition: service_healthy` en los routers y el
servidor. Ahora se guardan todos los registros del arranque (unas 16 líneas
por router).

> Desde Docker 20.10, `docker logs <contenedor>` funciona aunque se use el
> driver `fluentd`, porque Docker guarda también una copia local (*dual
> logging*).

## 4.8 Plan de pruebas

```
$ cd 3_Practica/2_Parte/codigo
$ sudo ./despliegue.py crear
$ sudo ./despliegue.py probar --informe /tmp/pruebas_docker.txt
```

`probar` ejecuta 41 pruebas en seis bloques y, con `--informe`, guarda el
resultado con el detalle de cada una (traceroutes y tablas de rutas):

| Bloque | Qué se prueba | Pruebas | Qué demuestra |
|---|---|---|---|
| 1 | Ping del anfitrión a las 17 direcciones de los contenedores, `GET /` y `GET /record` al servidor | 19 | El anfitrión llega a todo el laboratorio y al servicio web, que además escribe datos |
| 2 | `traceroute` del anfitrión a cada PC | 4 | Los paquetes siguen el camino de las tablas: RA, RB, RC o RD |
| 3 | Desde cada contenedor: ping a las 18 direcciones (incluido el anfitrión) y `wget` del servidor web | 9 | Conectividad global, en todos los sentidos, y acceso web desde las máquinas inferiores |
| 4 | `traceroute` de PC1 a 8.8.8.8, un destino de fuera del laboratorio | 1 | No hay bucles: RA aparece una sola vez y responde que la red es inalcanzable (apartado 4.3.3) |
| 5 | `show ip route` en cada router; debe haber rutas `S>*` | 4 | FRR ha instalado las rutas estáticas en el kernel |
| 6 | Registros de cada router en `logs/frr/` | 4 | fluentd guarda los datos de FRR en la ruta indicada |

Detalles de implementación:

- El bloque 3 ejecuta dentro de cada contenedor un pequeño script de shell
  (`prueba_contenedor()`) que hace los 18 pings y el `wget` y devuelve una
  línea con el número de aciertos, el resultado web y las direcciones que
  fallan. Así cada contenedor es una sola llamada a `docker exec`, y no 19.
- El bloque 6 espera 6 s antes de mirar los ficheros, porque fluentd vuelca
  cada 5 s.
- El código de salida es 0 sólo si pasan todas las pruebas, así que `probar`
  también sirve en un script.

Resultado en nuestro equipo, **41 de 41**:

![](3_Practica/2_Parte/documentacion/capturas/docker_crear_probar.png){width="62%"}

El informe completo está en
`3_Practica/2_Parte/documentacion/salidas/pruebas_docker.txt`. Un extracto:

```
Plan de pruebas (Docker) - 2026-12-31 09:24:53
Resultado: 41/41 pruebas correctas

[OK] anfitrion ping 10.100.0.1   (ra)
...
[OK] anfitrion HTTP GET http://10.100.0.11:3000/ -> 200
[OK] anfitrion HTTP GET /record (escritura de datos)
[OK] anfitrion traceroute 10.0.1.10
       1  10.200.0.1  0.648 ms
       2  10.1.0.2  0.598 ms
       3  10.2.0.2  0.555 ms
       4  10.0.1.10  0.514 ms
...
[OK] ra        18/18 IPs, web=200
[OK] rb        18/18 IPs, web=200
...
[OK] pc4       18/18 IPs, web=200
[OK] pc1       traceroute 8.8.8.8: RA responde 'red inalcanzable' (sin bucle)
       1  10.0.1.1  0.004 ms
       2  10.2.0.1  0.001 ms
       3  10.1.0.1  0.001 ms !N
```

Los contenedores en marcha, con fluentd en estado `healthy`:

![](3_Practica/2_Parte/documentacion/capturas/docker_ps.png)

Y el servidor web desde el navegador del anfitrión, a través de RA:

![](3_Practica/2_Parte/documentacion/capturas/docker_web.png){width="85%"}

## 4.9 Comprobaciones manuales útiles

```
$ docker compose -p lab3103 ps                     # contenedores del proyecto
$ docker network ls | grep lab3103                 # las 9 redes (+ la de fluentd)
$ docker network inspect lab3103-ab                # subred, puerta de enlace y equipos
$ ip -br addr show | grep dk-                      # sólo dk-prof tiene dirección
$ ip route | grep 10.200.0.1                       # rutas del anfitrión vía RA
$ docker exec rb vtysh -c 'show ip route'          # tabla de RB
$ docker exec rb vtysh -c 'show running-config'    # configuración aplicada
$ sudo ./despliegue.py consola rb                  # vtysh interactivo
$ docker exec pc1 traceroute -n 10.100.0.11        # camino PC1 -> servidor
$ docker exec pc3 wget -qO- http://10.100.0.11:3000/ | head
$ sudo tcpdump -ni dk-ab icmp                      # ver el tráfico que cruza RA-RB
$ ls -l logs/frr logs/web                          # ficheros de fluentd
$ docker logs ra                                   # salida del router (dual logging)
```

Una prueba interesante es `sudo tcpdump -ni dk-bd icmp` en una terminal y
`ping 10.0.4.10` en otra: se ven las peticiones y respuestas cruzando el
enlace RB–RD, con origen 10.200.0.2. Si se hace ping a 10.0.1.10, no aparece
nada en `dk-bd`, porque va por la otra rama.

## 4.10 Configuraciones adicionales

Además de lo mínimo que pide el enunciado:

- **El anfitrión es un equipo más de la red** (el PC Profesor), sin dirección
  en las redes del laboratorio: llega a todo a través de los routers.
- **fluentd recoge también los registros del servidor web** (`logs/web/`),
  no sólo los de FRR.
- **Los routers y el servidor esperan a fluentd**, para no perder registros.
- **FRR registra con marcas de tiempo en milisegundos** y en nivel
  *informational*.
- **Reinicio automático** de todos los contenedores (`restart:
  unless-stopped`).
- **Plan de pruebas automático** de 41 pruebas, con informe, que comprueba
  también que no haya bucles de encaminamiento.
- **Generación completa desde el plan de numeración**: para cambiar
  direcciones o rutas basta con editar dos diccionarios.
- **Imágenes con versión fija**, para que el despliegue sea reproducible.
- **Comprobaciones previas**: conflicto con la red de la práctica 2 y con
  LXC.
- **Consola integrada**: `consola <router>` abre `vtysh`.

## 4.11 Problemas encontrados y soluciones

| Problema o decisión | Causa | Solución |
|---|---|---|
| Los enlaces /30 del plano no caben en Docker | Docker necesita una dirección libre para la puerta de enlace | Enlaces /29, con la puerta de enlace en la .6 |
| El anfitrión llegaría a los equipos sin pasar por los routers | Docker pone la puerta de enlace en el puente del anfitrión | `inhibit_ipv4` (o quitar la dirección) y rutas vía RA |
| Los routers tenían una ruta por defecto inútil | Docker la pone hacia la puerta de enlace de la red | `ip route del default` en `arranque.sh` |
| fluentd sólo guardaba 2 o 3 líneas por router | Los routers arrancaban antes que fluentd | `healthcheck` y `depends_on: service_healthy` |
| Carpeta llamada literalmente `${tag[1]}` | El buffer de fluentd no sustituye el marcador | `path` explícito para cada buffer |
| Anclas `&id001` en el Compose generado | PyYAML reutiliza los objetos repetidos | *Dumper* `SinAnclas` con `ignore_aliases` |
| Registro lleno de órdenes de `vtysh` | `log commands` | Se quitó esa línea de `frr.conf` |
| El servidor terminaba con `EADDRINUSE` | `npm start` abre el puerto dos veces | `node app.js` |
| Sin Internet no se puede construir la imagen | El `Dockerfile` clona de GitHub e instala de npm | Opción `--sin-construir` |
| Error si la red de la práctica 2 estaba desplegada | Ambas usan 10.200.0.2 | `comprobar_anfitrion` avisa antes de empezar |
| Con Docker 28, los pings a las direcciones de los routers en otras redes fallaban | Reglas de la tabla `raw` que descartan los paquetes que no llegan por la red del contenedor | `gateway_mode_ipv4: nat-unprotected` en las redes (y `bridge-nf-call-iptables = 0` sólo con Docker 28.0 y 28.1) |
| Un destino de fuera del laboratorio rebotaba entre RA y RB hasta agotar el TTL | RA y RB tenían cada uno su ruta por defecto hacia el otro | RA con rutas concretas hacia RB y sin ruta por defecto (apartado 4.3.3) |
| `esperar` no daba nunca por listo a RA | Buscaba la ruta por defecto, que RA ya no tiene | Comprobar que hay rutas de FRR en el kernel (`proto 196`) |
| LXC y el laboratorio se quitaban la ruta de 10.0.3.0/24 | La red de LXC es la misma subred que la RED 3 | `comprobar_anfitrion` se niega a desplegar si `lxcbr0` tiene esa ruta |


# 5. Parte 3: Kubernetes

## 5.1 Conceptos

### 5.1.1 Qué es Kubernetes

Kubernetes es un **orquestador**: gestiona contenedores en un clúster de
máquinas. Se le dice qué estado se quiere (por ejemplo, «3 copias de nginx») y
se encarga de conseguirlo y mantenerlo. Si un contenedor muere, lo sustituye;
si se cambia la versión, la actualiza.

Un clúster tiene dos partes:

| Componente | Dónde | Función |
|---|---|---|
| `kube-apiserver` | Plano de control | La API REST por la que pasa todo: `kubectl` habla con él |
| `etcd` | Plano de control | Base de datos clave-valor con el estado del clúster |
| `kube-scheduler` | Plano de control | Decide en qué nodo se ejecuta cada pod |
| `kube-controller-manager` | Plano de control | Ejecuta los controladores (ReplicaSet, Deployment...) |
| `kubelet` | Cada nodo | Arranca y vigila los contenedores de los pods de su nodo |
| *Container runtime* | Cada nodo | Ejecuta los contenedores (aquí, containerd) |
| `kube-proxy` y CNI | Cada nodo | Red de los pods y de los servicios |

### 5.1.2 minikube

minikube crea un clúster de Kubernetes de **un solo nodo** en el propio PC.
Con `--driver=docker`, el nodo es un contenedor de Docker que dentro lleva el
plano de control y el kubelet. En nuestra ejecución, minikube 1.39 creó el
nodo con 2 CPU y 7600 MB de memoria, con Kubernetes v1.37.0 sobre containerd
2.3.4.

`kubectl` es el cliente de línea de órdenes. minikube lo configura
(`~/.kube/config`) para que hable con el clúster.

### 5.1.3 Los objetos de las actividades

- **Pod.** Es la unidad mínima que se despliega. Tiene uno o varios
  contenedores que comparten la red (la misma IP; se ven por `localhost`) y
  pueden compartir volúmenes. Es efímero: si muere, nadie lo resucita, salvo
  que lo gestione un controlador.
- **ReplicaSet.** Mantiene un número de pods (`replicas`) que cumplen un
  **selector** de etiquetas. Si hay menos, crea pods desde su plantilla
  (`template`); si hay más, borra los que sobran.
- **Deployment.** Gestiona ReplicaSets. Cada versión de la plantilla tiene
  su propio ReplicaSet, y el Deployment pasa los pods de uno a otro de forma
  progresiva (*rolling update*). Guarda un historial de versiones y permite
  volver a una anterior.

### 5.1.4 Etiquetas, selectores y propietarios

Las **etiquetas** (*labels*) son pares clave-valor que se ponen a los objetos,
como `app: server`. Un **selector** elige objetos por sus etiquetas:
`kubectl get pods -l app=server`. Así encuentra un ReplicaSet «sus» pods.

Cuando un controlador gestiona un objeto, Kubernetes lo anota en el campo
`metadata.ownerReferences` del objeto gestionado: el tipo y el nombre del
propietario, y `controller: true`. El recolector de basura lo usa al borrar
en cascada: si se borra el ReplicaSet, se borran sus pods.

### 5.1.5 Modelo declarativo y bucle de reconciliación

En las actividades 2 a 5 no se le dice a Kubernetes *qué hacer*, sino *cómo
debe quedar*: se escribe un manifiesto YAML y se aplica con `kubectl apply
-f`. Cada controlador ejecuta continuamente el mismo bucle:

1. Observar el estado actual.
2. Compararlo con el deseado.
3. Actuar para acercarlos.

Las actividades 2 y 3 enseñan las consecuencias de este bucle en el
ReplicaSet: adopta pods que ya existen, y no toca los que ya cumplen el
número de réplicas.

La actividad 1 usa la forma **imperativa** (`kubectl run`): una orden que crea
un objeto directamente.

## 5.2 El script `actividades.sh`

Ejecuta las actividades paso a paso, mostrando en verde cada orden antes de
ejecutarla, como si se tecleara. Con `PAUSA=1` se detiene tras cada paso, para
hacer las capturas.

```
$ cd 3_Practica/3_Parte/codigo
$ ./actividades.sh preparar            # instala kubectl y minikube, arranca el clúster
$ PAUSA=1 ./actividades.sh todas       # actividades 1 a 5
$ PAUSA=1 ./actividades.sh 3           # sólo una actividad
$ ./actividades.sh limpiar             # borra lo creado
```

### 5.2.1 Cabecera y funciones auxiliares

```bash
set -uo pipefail
cd "$(dirname "$0")/manifiestos" || exit 1
export MINIKUBE_IN_STYLE=false       # minikube sin emojis

ejecutar() { printf '\n\033[1;32m$ %s\033[0m\n' "$*"; "$@"; }
pausa() { [ -n "${PAUSA:-}" ] && read -rp "   (Intro para seguir) " _; return 0; }
titulo() { echo -e "\n\033[1;36m===== $* =====\033[0m"; }
pods_listos() { kubectl wait --for=condition=Ready pod -l "$1" --timeout=180s >/dev/null; }
```

- Aquí **no** se usa `set -e`, a diferencia de la parte 1. Algunas órdenes
  pueden fallar sin que el resto de la actividad pierda sentido, y el script
  debe seguir: por ejemplo, `kubectl rollout status` termina con error si se
  agota su tiempo (la primera vez, mientras se descargan las imágenes), o
  `diff` devuelve 1 cuando los ficheros son distintos, que es lo normal.
- `cd .../manifiestos`: los YAML se nombran sin ruta.
- `MINIKUBE_IN_STYLE=false` quita los emojis de la salida de minikube.
- `ejecutar` imprime la orden en verde, con un `$` delante, y la ejecuta.
  `printf '%s'` evita que se interpreten secuencias como `\n` dentro de la
  orden (por ejemplo, en la plantilla `jsonpath` de la actividad 2).
- `pausa` sólo espera si `PAUSA` está definida.
- `pods_listos` espera a que los pods con una etiqueta estén `Ready`.

### 5.2.2 `preparar` y `comprobar_cluster`

```bash
preparar() {
    if ! command -v kubectl >/dev/null; then
        curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
        sudo install /tmp/kubectl /usr/local/bin/kubectl
    fi
    if ! command -v minikube >/dev/null; then
        curl -fsSLo /tmp/minikube https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
        sudo install /tmp/minikube /usr/local/bin/minikube
    fi
    local extra=()
    [ "$(id -u)" -eq 0 ] && extra=(--force)
    if [ "$(id -u)" -ne 0 ] && ! docker version >/dev/null 2>&1; then
        error "su usuario no puede usar Docker (minikube lo necesita). ..."
    fi
    ejecutar minikube start --driver=docker "${extra[@]}" || error "minikube no ha arrancado"
    comprobar_cluster
    ejecutar kubectl get nodes
}
```

1. Instala `kubectl` (la última versión estable, que se consulta en
   `stable.txt`) y `minikube` si no están. Son binarios sueltos: basta con
   copiarlos a `/usr/local/bin` con `install`.
2. El driver docker de minikube se niega a funcionar como root, salvo con
   `--force`. Como usuario normal, el usuario tiene que poder usar Docker sin
   `sudo`. Si no puede, el script explica cómo arreglarlo, en vez de dejar
   que minikube falle con un mensaje confuso.
3. `minikube start --driver=docker` crea el clúster.

```bash
comprobar_cluster() {
    kubectl get nodes >/dev/null 2>&1 || error "no hay clúster ..."
    kubectl wait --for=condition=Ready node --all --timeout=300s >/dev/null
    for _ in $(seq 1 60); do
        kubectl get serviceaccount default >/dev/null 2>&1 && return 0
        sleep 2
    done
    error "no existe la cuenta de servicio default"
}
```

`comprobar_cluster` se ejecuta antes de cada actividad. Espera a que el nodo
esté `Ready` y a que exista la cuenta de servicio `default`. Esa cuenta la
crea un controlador unos segundos después de arrancar el clúster. Mientras no
existe, la API rechaza cualquier pod. El problema real que nos encontramos se
explica en el apartado 5.3.

### 5.2.3 Actividades y limpieza

Cada actividad es una función, `actividad1` a `actividad5`, que se explica en
su apartado. `limpiar` borra el Deployment, el ReplicaSet y los pods
(`--ignore-not-found` evita errores si ya no existen). El `case` final elige
qué ejecutar.

## 5.3 Preparación del clúster

```
$ ./actividades.sh preparar
$ minikube start --driver=docker
```

minikube descarga su imagen base (`kicbase`) y la precarga de imágenes de
Kubernetes v1.37.0 (unos 850 MB en total la primera vez). Después crea el
contenedor del nodo (2 CPU, 7600 MB), prepara Kubernetes sobre containerd,
configura la red de los pods (CNI) y habilita los complementos
`storage-provisioner` y `default-storageclass`.

Aparecieron dos problemas:

1. **`PROVIDER_DOCKER_NEWGRP`.** minikube no podía usar Docker porque nuestro
   usuario no estaba en el grupo `docker`. Solución: `sudo usermod -aG docker
   $USER` y `newgrp docker`. `newgrp` abre una shell con el grupo nuevo; sin
   él, habría que cerrar la sesión y volver a entrar. Ahora el script lo
   comprueba antes y lo explica.
2. **`serviceaccount "default" not found`.** Lanzando las actividades nada más
   crear el clúster, la primera falló:

   ```
   $ kubectl get nodes
   NAME       STATUS     ROLES           AGE   VERSION
   minikube   NotReady   control-plane   4s    v1.37.0

   $ kubectl run nginx-pod --image=nginx:alpine --port=80
   Error from server (Forbidden): pods "nginx-pod" is forbidden: error looking up
   service account default/default: serviceaccount "default" not found
   ```

   El nodo aún estaba `NotReady` y la cuenta de servicio `default` aún no
   existía. Todo pod se ejecuta con una cuenta de servicio, y si no se indica
   ninguna se usa `default`. La API rechaza el pod si esa cuenta no existe.
   Solución: `comprobar_cluster` espera a ambas cosas.

## 5.4 Actividad 1: pod desde la línea de comandos y port forwarding

> *Genere un nuevo pod utilizando la línea de comandos utilizando la imagen
> ‘alpine’ de nginx. Mediante asignación de puerto, port forwarding y
> navegador web, compruebe que es capaz de acceder a su servidor web.*

```bash
kubectl run nginx-pod --image=nginx:alpine --port=80
kubectl wait --for=condition=Ready pod/nginx-pod --timeout=180s
kubectl get pod nginx-pod -o wide
kubectl port-forward pod/nginx-pod 8080:80 &
curl -s http://localhost:8080 | grep -i title
```

| Orden | Qué hace |
|---|---|
| `kubectl run nginx-pod --image=nginx:alpine --port=80` | Crea un pod llamado `nginx-pod` con un contenedor de la imagen `nginx:alpine`. `--port=80` declara el puerto del contenedor (`containerPort`): es la «asignación de puerto» del enunciado. `kubectl run` le pone la etiqueta `run=nginx-pod`. |
| `kubectl wait --for=condition=Ready` | Espera a que se descargue la imagen y el contenedor esté en marcha |
| `kubectl get pod -o wide` | Muestra el estado, la IP del pod y el nodo |
| `kubectl port-forward pod/nginx-pod 8080:80` | Abre el puerto 8080 en el anfitrión y reenvía cada conexión al puerto 80 del pod. Se deja en segundo plano (`&`). |
| `curl http://localhost:8080` | Pide la página por el túnel |

**Por qué hace falta el port forwarding.** El pod tiene la IP 10.244.0.18,
de la red interna de pods del clúster (10.244.0.0/16 en minikube). Esa red
existe dentro del nodo, que es un contenedor de Docker, y no es accesible
desde el anfitrión. `kubectl port-forward` abre un túnel: kubectl escucha en
`localhost:8080`, envía cada conexión a la API de Kubernetes, la API la pasa
al kubelet del nodo y el kubelet la conecta al puerto 80 dentro del pod.
Funciona aunque el pod sea inaccesible por red.

Salida:

```
$ kubectl run nginx-pod --image=nginx:alpine --port=80
pod/nginx-pod created

$ kubectl wait --for=condition=Ready pod/nginx-pod --timeout=180s
pod/nginx-pod condition met

$ kubectl get pod nginx-pod -o wide
NAME        READY   STATUS    RESTARTS   AGE   IP            NODE       NOMINATED NODE   READINESS GATES
nginx-pod   1/1     Running   0          0s    10.244.0.18   minikube   <none>           <none>

$ kubectl port-forward pod/nginx-pod 8080:80 &

$ curl -s http://localhost:8080 | grep -i title
<title>Welcome to nginx!</title>
```

`READY 1/1` indica que hay un contenedor y está listo. En el navegador del
anfitrión, `http://localhost:8080` muestra la página de bienvenida de nginx:

![](3_Practica/3_Parte/documentacion/capturas/k8s_1_navegador.png){width="80%"}

## 5.5 Actividad 2: pod con etiqueta y ReplicaSet que lo adopta

> *A través de un manifiesto YAML genere un nuevo pod con el label
> “app:server”, de nuevo, utilizando la imagen ‘alpine de nginx.
> Seguidamente, genere un ReplicaSet a través de manifiesto YAML, de manera
> que adopte el pod que acaba de crear. ¿Cómo puede saber qué pod está
> gestionado por el ReplicaSet?*

### 5.5.1 El pod

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: manual-server
  labels:
    app: server
spec:
  containers:
    - name: nginx
      image: nginx:alpine
      ports:
        - containerPort: 80
```

| Campo | Significado |
|---|---|
| `apiVersion: v1`, `kind: Pod` | Tipo de objeto. Los pods están en el grupo básico de la API, `v1`. |
| `metadata.name` | Nombre del pod. Lo elegimos nosotros, y así se distingue de los que cree el ReplicaSet. |
| `metadata.labels` | La etiqueta `app: server` que pide el enunciado |
| `spec.containers` | Lista de contenedores: uno, `nginx`, con la imagen `nginx:alpine` y el puerto 80 |

### 5.5.2 El ReplicaSet

```yaml
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: rs-server
spec:
  replicas: 1
  selector:
    matchLabels:
      app: server
  template:
    metadata:
      labels:
        app: server
    spec:
      containers:
        - name: nginx
          image: nginx:alpine
          ports:
            - containerPort: 80
```

| Campo | Significado |
|---|---|
| `apiVersion: apps/v1` | Los ReplicaSets y los Deployments están en el grupo `apps` |
| `replicas: 1` | Número de pods que debe haber |
| `selector.matchLabels: app: server` | Qué pods cuentan como suyos: los que tienen esa etiqueta. **Es lo que hace que adopte `manual-server`.** |
| `template` | Plantilla para crear pods nuevos cuando falten. Sus etiquetas deben cumplir el selector, o la API rechaza el ReplicaSet. |

**Cómo se produce la adopción.** El controlador de ReplicaSets busca los pods
del espacio de nombres que cumplen el selector. Si encuentra uno que no tiene
propietario, lo **adopta**: le añade una `ownerReference` que apunta al
ReplicaSet. Después cuenta: quiere 1 réplica y ya tiene 1, así que no crea
ninguna. Si hubiéramos pedido `replicas: 3`, habría adoptado `manual-server` y
creado otros dos desde la plantilla.

```
$ kubectl apply -f 2-pod-server.yaml
pod/manual-server created

$ kubectl apply -f 2-rs-server.yaml
replicaset.apps/rs-server created

$ kubectl get rs rs-server
NAME        DESIRED   CURRENT   READY   AGE
rs-server   1         1         1       3s

$ kubectl get pods --show-labels
NAME            READY   STATUS    RESTARTS   AGE   LABELS
manual-server   1/1     Running   0          4s    app=server
nginx-pod       1/1     Running   0          67s   run=nginx-pod
```

Se ve que la adopción ha funcionado:

- El ReplicaSet tiene 1 réplica deseada (`DESIRED`), 1 actual y 1 lista.
- No aparece ningún pod `rs-server-xxxxx`. Si el ReplicaSet hubiera creado un
  pod, tendría ese nombre (el del ReplicaSet y un sufijo aleatorio). La réplica
  es `manual-server`.
- `nginx-pod`, de la actividad 1, no le afecta: su etiqueta es
  `run=nginx-pod`, que no cumple el selector.

![](3_Practica/3_Parte/documentacion/capturas/recortes/k8s_2_replicaset.png)

### 5.5.3 ¿Cómo saber qué pod gestiona el ReplicaSet?

Hay varias formas:

1. **`ownerReferences` del pod.** Es el dato definitivo: Kubernetes lo añade
   al adoptarlo.

   ```
   $ kubectl get pod manual-server -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}'
   ReplicaSet/rs-server
   ```

   Con `kubectl get pod manual-server -o yaml` se ve completo: `apiVersion:
   apps/v1`, `kind: ReplicaSet`, `name: rs-server`, el `uid` del ReplicaSet,
   `controller: true` y `blockOwnerDeletion: true`.

2. **`Controlled By` en `kubectl describe pod`**, que es la forma legible del
   mismo campo:

   ```
   $ kubectl describe pod manual-server | grep 'Controlled By'
   Controlled By:  ReplicaSet/rs-server
   ```

3. **El selector.** `kubectl get pods -l app=server` lista los pods que
   cumplen el selector del ReplicaSet, que son los candidatos a ser suyos.
   Es una pista, no una prueba: un pod con la etiqueta podría tener ya otro
   propietario.

4. **`kubectl describe rs rs-server`** muestra el selector, `Pods Status: 1
   Running` y los eventos. Al adoptar no aparece ningún evento
   `SuccessfulCreate`, lo que confirma que no ha creado ningún pod.

![](3_Practica/3_Parte/documentacion/capturas/k8s_2_ownerreferences.png)

Una consecuencia de la adopción: si ahora se borra el ReplicaSet, se borra
también `manual-server`, porque el recolector de basura sigue la
`ownerReference`. Para conservarlo habría que usar `kubectl delete rs
rs-server --cascade=orphan`.

## 5.6 Actividad 3: ReplicaSet con 2 réplicas de 2 contenedores

> *Actualice el manifiesto YAML del ReplicaSet para que incluya dos réplicas
> de un pod, con dos contenedores cada uno. Tras su aplicación, ¿cree que la
> actualización ha sido correcta? Si no, ¿qué está pasando y cómo podría
> solucionarse de manera manual?*

### 5.6.1 El manifiesto nuevo

Respecto al de la actividad 2, cambian dos cosas: `replicas: 2` y un segundo
contenedor en la plantilla (se omite el cambio del comentario inicial):

```
$ diff 2-rs-server.yaml 3-rs-server.yaml
7c9
<   replicas: 1
---
>   replicas: 2
20a23,25
>         - name: comprobador
>           image: busybox:1.36
>           command: ["sh", "-c", "while true; do wget -q -O /dev/null http://localhost:80 && echo nginx OK; sleep 10; done"]
```

El segundo contenedor, `comprobador`, es un *sidecar*: un contenedor auxiliar
que acompaña al principal. Cada 10 segundos pide la página a nginx por
`localhost:80` y, si responde, escribe `nginx OK`. Funciona porque los
contenedores de un pod **comparten el namespace de red**: para `comprobador`,
nginx está en su propio `localhost`. Así, el segundo contenedor hace algo útil
y demuestra una propiedad de los pods.

### 5.6.2 Qué ocurre al aplicarlo

```
$ kubectl apply -f 3-rs-server.yaml
replicaset.apps/rs-server configured

$ kubectl get pods -l app=server -o custom-columns=POD:.metadata.name,CONTENEDORES:.spec.containers[*].name,CREADO_POR:.metadata.ownerReferences[0].name
POD               CONTENEDORES        CREADO_POR
manual-server     nginx               rs-server
rs-server-qfqzf   nginx,comprobador   rs-server

$ kubectl get pods -l app=server
NAME              READY   STATUS    RESTARTS   AGE
manual-server     1/1     Running   0          2m32s
rs-server-qfqzf   2/2     Running   0          5s
```

`-o custom-columns` define columnas a medida con expresiones sobre los campos
del objeto. Aquí: el nombre, los nombres de los contenedores y el propietario.

![](3_Practica/3_Parte/documentacion/capturas/recortes/k8s_3_actualizacion.png)

**La actualización no ha sido correcta.** Hay 2 réplicas, como se pedía, pero
no son iguales:

- `rs-server-qfqzf` es nuevo, tiene los dos contenedores (`READY 2/2`) y tiene
  5 segundos de vida.
- `manual-server` sigue con un solo contenedor (`1/1`) y con su edad de antes:
  nadie lo ha tocado.

### 5.6.3 Qué está pasando

El ReplicaSet **sólo garantiza el número de réplicas**. Su bucle de
reconciliación cuenta los pods que cumplen el selector y los compara con
`replicas`. No comprueba si esos pods coinciden con la plantilla.

Al aplicar el manifiesto nuevo:

1. La plantilla cambia, pero la plantilla sólo se usa **para crear pods
   nuevos**. Los existentes no se modifican.
2. El controlador cuenta: quiere 2 y tiene 1 (`manual-server`). Crea 1 pod con
   la plantilla nueva: `rs-server-qfqzf`, con dos contenedores.
3. Ahora tiene 2 de 2. Para el ReplicaSet está todo correcto, y no hace nada
   más.

Además, los contenedores de un pod que ya existe no se pueden cambiar:
Kubernetes no permite añadir contenedores normales a un pod en marcha (sólo
contenedores efímeros de depuración). La única forma de que un pod tenga la
plantilla nueva es crearlo de nuevo.

### 5.6.4 Solución manual

Borrar los pods antiguos. El ReplicaSet detecta que falta una réplica y la
crea con la plantilla actual:

```
$ kubectl delete pod manual-server
pod "manual-server" deleted from default namespace

$ kubectl get pods -l app=server -o custom-columns=...
POD               CONTENEDORES        CREADO_POR
rs-server-98q86   nginx,comprobador   rs-server
rs-server-qfqzf   nginx,comprobador   rs-server

$ kubectl logs rs-server-98q86 -c comprobador --tail=3
nginx OK
```

Ahora las dos réplicas tienen los dos contenedores. `kubectl logs ... -c
comprobador` muestra la salida de un contenedor concreto del pod (con más de
uno hay que indicar cuál con `-c`), y `nginx OK` confirma que el *sidecar*
llega a nginx por `localhost`.

![](3_Practica/3_Parte/documentacion/capturas/recortes/k8s_3_solucion.png)

Otras soluciones manuales:

- Escalar a 0 y volver a 2 (`kubectl scale rs rs-server --replicas=0` y
  después `--replicas=2`). Se recrean todos, pero hay un momento sin servicio.
- Borrar todos los pods a la vez (`kubectl delete pods -l app=server`). Mismo
  inconveniente.
- Borrarlos uno a uno, esperando a que el nuevo esté listo antes de borrar el
  siguiente. Mantiene el servicio, pero es manual y propenso a errores.

Esta última es justo la que automatiza un **Deployment**: por eso los
ReplicaSets casi nunca se usan directamente. Es lo que se ve en la actividad
4.

## 5.7 Actividad 4: Deployment y actualización a python 3.6

> *Cree un Deployment en el que se mantengan 3 réplicas de un pod, con un
> contenedor que despliegue la imagen ‘alpine’ de nginx. Seguidamente,
> realice una actualización del manifiesto YAML del deployment para que el
> contenedor utilice una imagen ‘alpine’ de python 3.6. Acuérdese de anotar
> convenientemente el cambio que se ha realizado. Compruebe en los logs cómo
> se ha ido realizando la actualización.*

### 5.7.1 El manifiesto

```yaml
# Actividades 4 y 5: Deployment con 3 réplicas (versión 1: nginx:alpine).
# La anotación change-cause queda en el historial (kubectl rollout history).
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  annotations:
    kubernetes.io/change-cause: "Versión 1: imagen nginx:alpine"
spec:
  replicas: 3
  # un pod nuevo sólo cuenta como disponible si sigue listo 10 s: si falla al
  # arrancar, la actualización se detiene y se conservan las réplicas antiguas
  minReadySeconds: 10
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: web
          image: nginx:alpine
          ports:
            - containerPort: 80
```

| Campo | Significado |
|---|---|
| `annotations: kubernetes.io/change-cause` | **La anotación del cambio** que pide el enunciado. Kubernetes la copia al ReplicaSet de cada versión, y `kubectl rollout history` la muestra en la columna `CHANGE-CAUSE`. |
| `replicas: 3` | Tres réplicas |
| `minReadySeconds: 10` | Un pod nuevo sólo cuenta como **disponible** si sigue listo durante 10 s (se explica abajo) |
| `selector` y `template` | Como en el ReplicaSet |
| `ports: containerPort: 80` | Documenta el puerto en el que escucha el contenedor (nginx y, en las versiones 2 y 3, Python) |

Las anotaciones son como las etiquetas, pero no sirven para seleccionar: son
información para personas o herramientas. Antes se usaba `kubectl apply
--record` para rellenar `change-cause` automáticamente con la orden
ejecutada, pero esa opción está obsoleta. Escribirla en el manifiesto es más
claro: la anotación describe el cambio y queda en el propio fichero.

Al aplicarlo, el Deployment crea un ReplicaSet (`web-9bd756c7f`) y este, los 3
pods. El sufijo `9bd756c7f` es un *hash* de la plantilla (etiqueta
`pod-template-hash`): cada versión distinta de la plantilla da un ReplicaSet
distinto.

```
$ kubectl apply -f 4-deployment-v1.yaml
deployment.apps/web created

$ kubectl rollout status deployment/web --timeout=180s
Waiting for deployment "web" rollout to finish: 0 of 3 updated replicas are available...
Waiting for deployment "web" rollout to finish: 1 of 3 updated replicas are available...
Waiting for deployment "web" rollout to finish: 2 of 3 updated replicas are available...
deployment "web" successfully rolled out
```

![](3_Practica/3_Parte/documentacion/capturas/recortes/k8s_4_deployment.png)

### 5.7.2 Cómo hace un Deployment una actualización

La estrategia por defecto es `RollingUpdate`, con dos parámetros:

- `maxSurge` (25 % por defecto): cuántos pods puede haber **por encima** de
  `replicas` durante la actualización. Se redondea hacia arriba.
- `maxUnavailable` (25 % por defecto): cuántos pods pueden faltar **por
  debajo** de `replicas`. Se redondea hacia abajo.

Con 3 réplicas: `maxSurge` = 25 % de 3 = 0,75, que se redondea a **1**; y
`maxUnavailable` = 0,75, que se redondea a **0**. Es decir, puede haber como
mucho 4 pods y, en todo momento, al menos 3 disponibles. La actualización
avanza así:

1. Crea un ReplicaSet nuevo con la plantilla nueva y lo escala a 1: hay 4
   pods.
2. Espera a que ese pod esté **disponible**.
3. Escala el ReplicaSet antiguo a 2 y el nuevo a 2. Repite hasta tener 3
   nuevos y 0 antiguos.

Si el pod nuevo nunca llega a estar disponible, el paso 3 nunca ocurre: la
actualización se detiene y los 3 pods antiguos siguen dando servicio.

### 5.7.3 Qué le pasa a la imagen de Python tal cual

La imagen `python:3.6-alpine` no tiene ningún servicio. Su orden por defecto es
`python3`, el intérprete interactivo. En un pod no tiene un teclado conectado
(la entrada estándar está cerrada), así que lee «fin de fichero» y termina
enseguida con código 0. Kubernetes muestra el contenedor como `Completed`.
Como la política de reinicio de los pods de un Deployment es `Always`, lo
vuelve a arrancar, termina otra vez... con esperas cada vez más largas entre
intentos (`CrashLoopBackOff`). La columna `RESTARTS` va subiendo.

**El papel de `minReadySeconds`.** Sin una sonda de disponibilidad
(*readiness probe*), un contenedor cuenta como listo en cuanto está en marcha.
El contenedor de Python está en marcha unos milisegundos, así que, sin
`minReadySeconds`, Kubernetes puede contarlo como disponible y seguir con la
actualización. Con `minReadySeconds: 10` tiene que seguir listo 10 segundos
seguidos, y nunca lo consigue.

Esto es lo que pasó en nuestra primera prueba, cuando el manifiesto sólo
cambiaba la imagen (tras esperar 30 s):

```
$ kubectl rollout status deployment/web --timeout=5s
Waiting for deployment "web" rollout to finish: 1 out of 3 new replicas have been updated...
error: timed out waiting for the condition

$ kubectl get rs -l app=web
NAME             DESIRED   CURRENT   READY   AGE
web-5f768bb997   1         1         0       35s
web-9bd756c7f    3         3         3       55s

$ kubectl get pods -l app=web
NAME                   READY   STATUS      RESTARTS      AGE
web-5f768bb997-6trm2   0/1     Completed   2 (34s ago)   35s
web-9bd756c7f-7xnrh    1/1     Running     0             55s
web-9bd756c7f-k7f9w    1/1     Running     0             55s
web-9bd756c7f-phvmm    1/1     Running     0             55s

$ kubectl describe deployment web | sed -n '/^Events/,$p'
Events:
  Type    Reason             Age   From                   Message
  ----    ------             ----  ----                   -------
  Normal  ScalingReplicaSet  55s   deployment-controller  Scaled up replica set web-9bd756c7f from 0 to 3
  Normal  ScalingReplicaSet  35s   deployment-controller  Scaled up replica set web-5f768bb997 from 0 to 1
```

![](3_Practica/3_Parte/documentacion/capturas/recortes/k8s_4_actualizacion.png)

Cómo se lee:

- **Eventos del Deployment**: primero escaló el ReplicaSet de nginx
  (`web-9bd756c7f`) de 0 a 3. Al actualizar, creó el de Python
  (`web-5f768bb997`) y lo escaló de 0 a 1. No hay más eventos: nunca redujo el
  de nginx.
- **ReplicaSets**: el nuevo quiere 1 pod y tiene 0 listos; el antiguo
  mantiene sus 3.
- **Pods**: el de Python está `Completed` con 2 reinicios; los 3 de nginx
  siguen `Running`.
- **`rollout status`**: se queda esperando con «1 out of 3 new replicas have
  been updated».

La actualización se quedó **detenida**: Kubernetes no retira la versión que
funciona hasta que la nueva demuestra que funciona, y el servicio no se
interrumpió. Si nadie hace nada, a los 10 minutos (`progressDeadlineSeconds`,
600 s por defecto) el Deployment marca la condición `Progressing=False` con el
motivo `ProgressDeadlineExceeded`, pero no vuelve atrás solo.

Es un buen ejemplo de la protección del Deployment, pero no cumple lo que pide
el enunciado: la actualización nunca termina y no hay ningún registro que
mirar (`kubectl logs` del pod de Python está vacío). Además, sin
`minReadySeconds` el resultado es peor, como muestra el experimento
siguiente.

### 5.7.4 Experimento: la misma actualización sin `minReadySeconds`

En una ejecución anterior, el Deployment no tenía `minReadySeconds`. Esta es
la salida real, sin las líneas repetidas de `rollout status` y con los
eventos abreviados:

```
$ kubectl rollout status deployment/web --timeout=45s
Waiting for deployment "web" rollout to finish: 1 out of 3 new replicas have been updated...
Waiting for deployment "web" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "web" rollout to finish: 1 old replicas are pending termination...
deployment "web" successfully rolled out

$ kubectl get pods -l app=web
NAME                   READY   STATUS        RESTARTS     AGE
web-5f768bb997-6xh8c   1/1     Running       1 (1s ago)   4s
web-5f768bb997-qb2cb   1/1     Running       0            1s
web-5f768bb997-rvzq9   1/1     Running       0            1s
web-9bd756c7f-mg4rw    0/1     Completed     0            5s
web-9bd756c7f-qwjgb    1/1     Terminating   0            5s

Events:
  ... Scaled up replica set web-5f768bb997 from 0 to 1
  ... Scaled down replica set web-9bd756c7f from 3 to 2
  ... Scaled up replica set web-5f768bb997 from 1 to 2
  ... Scaled down replica set web-9bd756c7f from 2 to 1
  ... Scaled up replica set web-5f768bb997 from 2 to 3
  ... Scaled down replica set web-9bd756c7f from 1 to 0
```

Cada pod de Python aparecía `Running` un instante y Kubernetes lo contaba como
disponible. La actualización «terminó con éxito»: los 3 nginx se retiraron y
quedaron 3 pods de Python que se reinician sin parar. **Nos quedamos sin
servicio.** Por eso en producción se usan sondas de disponibilidad y
`minReadySeconds`: sin ellas, el Deployment no puede saber si la versión nueva
funciona de verdad.

### 5.7.5 La solución: un servicio en la imagen de Python

Para que la versión 2 sea una versión que funciona, el contenedor de Python
tiene que hacer algo que dure, como nginx. La biblioteca estándar de Python
trae un servidor web, `http.server`, así que basta con indicar la orden del
contenedor (`command`): `python -u -m http.server 80` sirve el directorio de
trabajo en el puerto 80, el mismo de nginx. `-u` desactiva el *buffer* de la
salida, para que su registro aparezca enseguida en `kubectl logs`. Este es el
cambio completo:

```
$ diff 4-deployment-v1.yaml 4-deployment-v2.yaml
1c1
< # Actividades 4 y 5: Deployment con 3 réplicas (versión 1: nginx:alpine).
---
> # Actividades 4 y 5: Deployment con 3 réplicas (versión 2: python:3.6-alpine).
8c8
<     kubernetes.io/change-cause: "Versión 1: imagen nginx:alpine"
---
>     kubernetes.io/change-cause: "Versión 2: imagen python:3.6-alpine"
24c24,27
<           image: nginx:alpine
---
>           image: python:3.6-alpine
>           # la imagen de python sólo trae el intérprete, que sin terminal termina
>           # al momento: el contenedor sirve una web en el 80, como nginx
>           command: ["python", "-u", "-m", "http.server", "80"]
```

Con este cambio, la actualización se completa siguiendo los pasos del
apartado 5.7.2. La actividad 4 de `actividades.sh` lo muestra con estas
órdenes:

```
$ kubectl apply -f 4-deployment-v2.yaml
$ kubectl rollout status deployment/web --timeout=300s
$ kubectl get rs -l app=web
$ kubectl get pods -l app=web
$ kubectl describe deployment web | sed -n '/^Events/,$p'
$ kubectl logs deployment/web
```

Qué se ve en cada una:

- **`rollout status`** avanza de réplica en réplica («1 out of 3 new replicas
  have been updated», «2 out of 3»..., «1 old replicas are pending
  termination») hasta «successfully rolled out». Cada paso tarda algo más de
  10 s, por `minReadySeconds`.
- **ReplicaSets**: el nuevo (Python) tiene 3 pods deseados y listos, y el
  antiguo (nginx) se queda con 0. El antiguo no se borra: es la revisión 1 del
  historial.
- **Pods**: los 3 son del ReplicaSet nuevo y están `Running`, sin reinicios.
- **Eventos del Deployment** (son «los logs» de la actualización): se alternan
  «Scaled up replica set web-<nuevo>» y «Scaled down replica set web-<antiguo>»,
  de 1 en 1, hasta 3 y 0.
- **`kubectl logs deployment/web`** muestra el registro de uno de los pods
  nuevos: «Serving HTTP on 0.0.0.0 port 80», el arranque del servidor de
  Python.

En todo momento hay al menos 3 pods disponibles (`maxUnavailable` = 0): el
servicio no se interrumpe durante la actualización.

![](3_Practica/documentacion/capturas_memoria/k8s_4_actualizacion.png)

## 5.8 Actividad 5: python 3.7, historial y vuelta a la versión 1

> *De nuevo, actualice el manifiesto YAML pasando ahora a una imagen
> ‘alpine’ de python 3.7. Compruebe ahora que todas las versiones están
> correctamente anotadas en el historial de versiones y despliegue de nuevo
> la primera versión del deployment, sin modificar el manifiesto YAML.*

### 5.8.1 Actualización a python 3.7 e historial

Se omite el cambio del comentario inicial en el `diff`:

```
$ diff 4-deployment-v2.yaml 5-deployment-v3.yaml
8c8
<     kubernetes.io/change-cause: "Versión 2: imagen python:3.6-alpine"
---
>     kubernetes.io/change-cause: "Versión 3: imagen python:3.7-alpine"
24c24
<           image: python:3.6-alpine
---
>           image: python:3.7-alpine

$ kubectl apply -f 5-deployment-v3.yaml
$ kubectl rollout status deployment/web --timeout=300s
$ kubectl get pods -l app=web
$ kubectl rollout history deployment/web
$ kubectl rollout history deployment/web --revision=2
```

Qué pasa:

- Se crea un tercer ReplicaSet (revisión 3) y el Deployment sustituye los 3
  pods de Python 3.6 por 3 de Python 3.7, de la misma forma progresiva que en
  la actividad 4.
- **El historial tiene las tres versiones, cada una con su anotación**:

```
REVISION  CHANGE-CAUSE
1         Versión 1: imagen nginx:alpine
2         Versión 2: imagen python:3.6-alpine
3         Versión 3: imagen python:3.7-alpine
```

Kubernetes guarda el número de revisión en cada ReplicaSet (anotación
`deployment.kubernetes.io/revision`) junto con la copia de `change-cause`.
Con `kubectl rollout history deployment/web --revision=2` se ve la plantilla
completa de esa revisión: la imagen `python:3.6-alpine` y su orden.

![](3_Practica/documentacion/capturas_memoria/k8s_5_historial.png)

### 5.8.2 Volver a la primera versión sin modificar el manifiesto

```
$ kubectl rollout undo deployment/web --to-revision=1
Warning: resource deployments/web was previously managed with 'kubectl apply'. Rolling back
will not update the kubectl.kubernetes.io/last-applied-configuration annotation, which may
cause unexpected behavior on future 'kubectl apply' operations. Consider using 'kubectl apply'
with your previous configuration file instead.
deployment.apps/web rolled back

$ kubectl rollout status deployment/web --timeout=300s
$ kubectl get rs,pods -l app=web
$ kubectl rollout history deployment/web
```

El aviso es el que dio kubectl en nuestra ejecución. El historial queda así:

```
REVISION  CHANGE-CAUSE
2         Versión 2: imagen python:3.6-alpine
3         Versión 3: imagen python:3.7-alpine
4         Versión 1: imagen nginx:alpine
```

![](3_Practica/documentacion/capturas_memoria/k8s_5_rollback.png)

**Qué hace `kubectl rollout undo --to-revision=1`:**

1. Busca el ReplicaSet de la revisión 1 (el de nginx) y copia su plantilla de
   pod, y su anotación `change-cause`, al Deployment. El fichero YAML no se
   toca: el cambio se hace directamente sobre el objeto del clúster.
2. El controlador ve que la plantilla del Deployment coincide con la de un
   ReplicaSet que ya existe, y lo reutiliza en vez de crear otro.
3. Ese ReplicaSet tiene 0 pods desde la actividad 4, así que el Deployment lo
   vuelve a escalar de 0 a 3 mientras reduce el de Python 3.7 de 3 a 0, con la
   misma actualización progresiva: `rollout status` tarda unos 30 s y el
   servicio no se interrumpe. Al final, `kubectl get deployment web -o
   jsonpath='{...image}'` vuelve a mostrar `nginx:alpine`.
4. En el historial, la revisión 1 desaparece y aparece como **revisión 4**. El
   número de revisión es del ReplicaSet, y ese ReplicaSet es ahora la versión
   más reciente. Su `CHANGE-CAUSE` sigue siendo «Versión 1: imagen
   nginx:alpine», porque la anotación se ha copiado con la plantilla.

Sin `--to-revision`, `rollout undo` vuelve a la revisión anterior a la actual.

**El aviso de kubectl.** `kubectl apply` guarda en el objeto la anotación
`kubectl.kubernetes.io/last-applied-configuration`, con el último manifiesto
aplicado (aquí, la versión 3). La usa en el siguiente `apply` para calcular
qué campos se han quitado del fichero. `rollout undo` cambia el Deployment sin
actualizar esa anotación, así que se queda desfasada: dice «versión 3»
mientras se ejecuta la versión 1. kubectl avisa de que un `apply` futuro
podría comportarse de forma inesperada. En nuestro caso no es un problema,
porque cada manifiesto es completo y el enunciado pide expresamente no
modificar el YAML. La alternativa que sugiere
el aviso, `kubectl apply -f 4-deployment-v1.yaml`, también volvería a nginx
sin modificar ningún fichero, y reutilizaría el mismo ReplicaSet.

### 5.8.3 Conclusión de las actividades 4 y 5

Comparado con el ReplicaSet de la actividad 3, el Deployment:

- actualiza los pods de forma **progresiva**, sin cortar el servicio;
- **no retira la versión que funciona** si la nueva no llega a estar
  disponible (con `minReadySeconds` o sondas), como vimos con la imagen de
  Python sin servicio;
- guarda un **historial anotado** de versiones;
- permite **volver a cualquier versión** con una sola orden, sin tocar los
  manifiestos.

## 5.9 Comandos útiles de Kubernetes

```
$ kubectl get all                                  # pods, ReplicaSets, Deployments, servicios
$ kubectl get pods -o wide --show-labels           # con IP, nodo y etiquetas
$ kubectl describe <tipo> <nombre>                 # detalle y eventos
$ kubectl get <tipo> <nombre> -o yaml              # el objeto completo, tal como lo guarda la API
$ kubectl logs <pod> [-c <contenedor>] [-f]        # salida de un contenedor
$ kubectl exec -it <pod> -- sh                     # shell dentro de un pod
$ kubectl get events --sort-by=.lastTimestamp      # eventos ordenados
$ kubectl rollout history deployment/web --revision=2   # detalle de una revisión
$ kubectl explain deployment.spec.strategy         # documentación de un campo
$ minikube dashboard                               # panel web del clúster
$ minikube stop  /  minikube delete                # parar / borrar el clúster
```


# 6. Cómo reproducir toda la práctica

Orden recomendado. Cada parte se destruye antes de pasar a la siguiente,
porque LXC y la RED 3 de Docker usan la misma subred. Para hacerlo a mano, sin
los scripts, se sigue `guia_paso_a_paso.pdf`.

```
# Requisitos (una vez)
$ sudo apt install python3-yaml traceroute curl
$ sudo usermod -aG docker $USER && newgrp docker

# Parte 1: LXC
$ cd 3_Practica/1_Parte/codigo
$ sudo ./desplegar_lxc.sh crear -n 3
$ sudo ./desplegar_lxc.sh probar
$ sudo ./desplegar_lxc.sh destruir

# Parte 2: Docker
$ cd ../../2_Parte/codigo
$ sudo ./despliegue.py crear
$ sudo ./despliegue.py probar --informe /tmp/pruebas_docker.txt
$ sudo ./despliegue.py logs -n 15
$ sudo ./despliegue.py destruir

# Parte 3: Kubernetes
$ cd ../../3_Parte/codigo
$ ./actividades.sh preparar
$ PAUSA=1 ./actividades.sh todas
$ ./actividades.sh limpiar
$ minikube delete                       # opcional: borra el clúster
```

## 6.1 Dónde están las evidencias

| Evidencia | Fichero |
|---|---|
| Enunciado | `3_Practica/documentacion/enunciado/Practica_3_enunciado.pdf` |
| LXC: contenedores y direcciones | `3_Practica/1_Parte/documentacion/capturas/lxc_estado.png` |
| LXC: servidor web en el navegador | `3_Practica/1_Parte/documentacion/capturas/lxc_web.png` |
| Docker: `crear` y `probar` (41/41) | `3_Practica/2_Parte/documentacion/capturas/docker_crear_probar.png` |
| Docker: contenedores en marcha | `3_Practica/2_Parte/documentacion/capturas/docker_ps.png` |
| Docker: servidor web desde el anfitrión | `3_Practica/2_Parte/documentacion/capturas/docker_web.png` |
| Docker: informe completo de las pruebas | `3_Practica/2_Parte/documentacion/salidas/pruebas_docker.txt` |
| Docker: registros de FRR guardados por fluentd | `3_Practica/2_Parte/documentacion/salidas/logs_fluentd_ra.txt` |
| Kubernetes: actividades 1 a 3 y primera prueba de la actividad 4 | `3_Practica/3_Parte/documentacion/capturas/` y `recortes/` |
| Kubernetes: actividades 4 y 5 con los manifiestos definitivos | `3_Practica/documentacion/capturas_memoria/k8s_4_actualizacion.png`, `k8s_5_historial.png` y `k8s_5_rollback.png` |
| Kubernetes: salida de la actividad 1 | `3_Practica/3_Parte/documentacion/salidas/k8s_actividad1.txt` |

## 6.2 Cómo se generan los documentos

La memoria, este documento y la guía paso a paso se escriben en Markdown, en
`3_Practica/documentacion/entregables/src/`:

- **La memoria** se genera en Word con el formato de la memoria de
  referencia: `3_Practica/documentacion/entregables/src/memoria_docx.py` convierte el Markdown con
  pandoc y monta el documento sobre una plantilla con python-docx. El PDF se
  obtiene de ese Word con LibreOffice. Los listados de los scripts se insertan
  desde los ficheros reales del repositorio (filtro `include.lua`), así que la
  memoria siempre muestra el código entregado.
- **Este documento y la guía paso a paso** se convierten con pandoc a HTML y
  se imprimen en PDF con Chromium, con la misma hoja de estilo que la guía de
  la práctica 2.

`3_Practica/documentacion/build_pdf.sh` lo regenera todo.

# 7. Referencias

1. Linux Containers, «LXC - Introduction». <https://linuxcontainers.org/lxc/introduction/>
2. GISAI, «SSR-master-server», GitHub. <https://github.com/gisai/SSR-master-server>
3. NodeSource, «NodeSource Node.js Binary Distributions». <https://github.com/nodesource/distributions>
4. nginx, «Using nginx as HTTP load balancer». <https://nginx.org/en/docs/http/load_balancing.html>
5. Docker, «Install Docker Engine on Ubuntu». <https://docs.docker.com/engine/install/ubuntu/>
6. Docker, «Bridge network driver». <https://docs.docker.com/engine/network/drivers/bridge/>
7. Docker, «Packet filtering and firewalls». <https://docs.docker.com/engine/network/packet-filtering-firewalls/>
8. Docker, «Compose file reference». <https://docs.docker.com/reference/compose-file/>
9. Docker, «Fluentd logging driver». <https://docs.docker.com/engine/logging/drivers/fluentd/>
10. FRRouting, «Static Route Commands (staticd)». <https://docs.frrouting.org/en/latest/static.html>
11. FRRouting, «frrouting/frr», Docker Hub. <https://hub.docker.com/r/frrouting/frr>
12. Fluentd, «out_file - Output Plugins». <https://docs.fluentd.org/output/file>
13. Fluentd, «Buffer Section Configurations». <https://docs.fluentd.org/configuration/buffer-section>
14. Kubernetes, «minikube start». <https://minikube.sigs.k8s.io/docs/start/>
15. Kubernetes, «Pods». <https://kubernetes.io/docs/concepts/workloads/pods/>
16. Kubernetes, «ReplicaSet». <https://kubernetes.io/docs/concepts/workloads/controllers/replicaset/>
17. Kubernetes, «Deployments». <https://kubernetes.io/docs/concepts/workloads/controllers/deployment/>
18. Kubernetes, «Use Port Forwarding to Access Applications in a Cluster». <https://kubernetes.io/docs/tasks/access-application-cluster/port-forward-access-application-cluster/>
19. Kubernetes, «Owners and Dependents». <https://kubernetes.io/docs/concepts/overview/working-with-objects/owners-dependents/>
