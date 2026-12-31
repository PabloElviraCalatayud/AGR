---
title: "Guía paso a paso de la práctica 3"
subtitle: "AGR — Hacer a mano lo que hacen los scripts, con las capturas de cada paso"
author: "Pablo Elvira Calatayud"
lang: es
header-includes: |
  <style>
  div.sourceCode > pre { border-left: 3px solid #2a6496; }
  div.captura { border: 1px dashed #2a6496; background: #f5f8fb; padding: 1mm 4mm;
                margin: 3mm 0; page-break-inside: avoid; }
  div.captura p { margin: 1mm 0; }
  /* los bloques de órdenes y las tablas largas pueden partirse entre páginas,
     con al menos 4 líneas a cada lado */
  div.sourceCode > pre { page-break-inside: auto; orphans: 4; widows: 4; }
  table { page-break-inside: auto; }
  tr { page-break-inside: avoid; }
  /* «Salida esperada:» y similares no se separan del recuadro que presentan */
  p:has(+ pre), p:has(+ div.sourceCode), p:has(+ table) { break-after: avoid; page-break-after: avoid; }
  </style>
---

# 0. Cómo usar esta guía

Los scripts de la práctica hacen cada parte con una sola orden:
`desplegar_lxc.sh` (LXC), `despliegue.py` (la red con Docker) y
`actividades.sh` (Kubernetes). Esta guía hace lo mismo **a mano**, orden a
orden, para ver qué pasa en cada momento. Al final de cada parte se repite con
el script y se compara el resultado.

Se sigue con `explicacion_detallada.pdf` al lado: la guía dice qué hacer y la
explicación, por qué. Cada paso tiene estos elementos:

| Elemento | Qué contiene |
|---|---|
| **Lee antes** | Apartado de la explicación que conviene leer antes del paso (§3.3.4 es el apartado 3.3.4) |
| Órdenes (recuadro con borde azul) | Lo que hay que ejecutar, listo para copiar y pegar |
| **Salida esperada** (recuadro gris) | Lo que debe aparecer, con la orden delante (`$`) para saber de dónde sale cada parte |
| **Captura** (recuadro discontinuo) | Qué capturar y con qué nombre guardarlo |
| **Si falla** | Los errores más probables y cómo resolverlos |

Las salidas de la parte 2 (Docker) son reales: se han obtenido ejecutando estas
mismas órdenes. Las de las partes 1 y 3 salen de nuestras ejecuciones de los
scripts o, cuando se indica, son orientativas. En todo caso cambiarán las
direcciones que reparte el DHCP de LXC, los sufijos aleatorios de los pods, las
fechas y los tiempos.

## 0.1 Antes de empezar

Los requisitos son los mismos que para los scripts (§0.3):

- Ubuntu con Docker Engine y el complemento `docker compose`.
- Su usuario en el grupo `docker`: `docker ps` debe funcionar sin `sudo`. Si no,
  `sudo usermod -aG docker $USER` y volver a iniciar la sesión.
- Algunas herramientas que Ubuntu no instala por defecto:

```{.bash .prep}
sudo apt update
sudo apt install -y traceroute tcpdump curl
```

No debe quedar nada desplegado de antes: ni la red de la práctica 2 ni lo que
crean los scripts de esta práctica. Si lo hubiera, se elimina con los propios
scripts. En toda la guía, cambie `~/AGR` por la carpeta donde tenga el
repositorio:

```{.bash .prep}
cd ~/AGR/2_Practica/2_Parte/codigo && sudo ./despliegue.py destruir
cd ~/AGR/3_Practica/1_Parte/codigo && sudo ./desplegar_lxc.sh destruir
cd ~/AGR/3_Practica/2_Parte/codigo && sudo ./despliegue.py destruir
```

## 0.2 Las capturas

Guárdelas en la carpeta `documentacion/capturas/manual/` de cada parte, con el
nombre que propone cada paso: `m1_...` en `3_Practica/1_Parte` (LXC), `m2_...`
en `3_Practica/2_Parte` (Docker) y `m3_...` en `3_Practica/3_Parte` (Kubernetes). La lista completa está en el apartado 4.

```{.bash .prep}
mkdir -p ~/AGR/3_Practica/1_Parte/documentacion/capturas/manual
mkdir -p ~/AGR/3_Practica/2_Parte/documentacion/capturas/manual
mkdir -p ~/AGR/3_Practica/3_Parte/documentacion/capturas/manual
```

- En Ubuntu, la tecla **Impr Pant** abre la herramienta de capturas, donde se
  elige área, ventana o pantalla completa. Las capturas quedan en
  `~/Imágenes/Capturas de pantalla/`; después se mueven a la carpeta anterior
  con su nombre.
- Haga `clear` antes de las órdenes que va a capturar y aumente la letra de la
  terminal (Ctrl+Mayús+«+») para que se lea bien.
- Si quiere guardar también el texto de una salida: `orden 2>&1 | tee salida.txt`.

## 0.3 Si usa zsh

- Copie las órdenes **sin** el `$` de las salidas esperadas: es el prompt.
- Los recuadros de órdenes no llevan comentarios, porque zsh interactivo no
  admite `#` salvo con `setopt interactivecomments`.
- Los argumentos con `[ ] * ? { } &` van entre comillas. Si los escribe a mano,
  mantenga las comillas: sin ellas, zsh responde `no matches found`.
- Las órdenes largas terminan en `\` y siguen en la línea siguiente: se pegan
  tal cual. También los ficheros que se crean con `cat > fichero <<'EOF'` y
  terminan en la línea `EOF`.
- Para copiar sin errores también puede abrir la fuente de esta guía,
  `3_Practica/documentacion/entregables/src/guia_paso_a_paso.md`.

# 1. Parte 1: LXC a mano

> **Lee antes:** §2.1 y §2.2 (contenedores, namespaces y cgroups), §3.1 (cómo
> funciona LXC) y §3.2 (qué se despliega).

Se crea un contenedor `web1` con Ubuntu 22.04, se le instala Node.js 22 y el
servidor, se deja como servicio y se accede desde el anfitrión. Después se
añaden una segunda instancia y un balanceador nginx. Es lo que hace
`desplegar_lxc.sh crear -n 2`.

## 1.1 Instalar LXC y ver su red

> **Lee antes:** §3.1 y §3.3.3.

```{.bash .lxc}
sudo apt install -y lxc lxc-templates
sudo systemctl start lxc-net
systemctl status lxc-net --no-pager
ip -br addr show lxcbr0
```

`lxc-net` crea el puente `lxcbr0` con la dirección 10.0.3.1/24, arranca
`dnsmasq` para dar a los contenedores dirección por DHCP y resolución de nombres,
y añade una regla de NAT para que salgan a Internet a través del anfitrión.

Salida esperada (orientativa):

```
$ systemctl status lxc-net --no-pager
● lxc-net.service - LXC network bridge setup
     Loaded: loaded (/usr/lib/systemd/system/lxc-net.service; enabled; preset: enabled)
     Active: active (exited) since ...
$ ip -br addr show lxcbr0
lxcbr0           DOWN           10.0.3.1/24
```

`active (exited)` es lo normal: el servicio prepara la red y termina. El puente
aparece `DOWN` hasta que se conecta el primer contenedor.

::: captura
**Captura `m1_01_lxcbr0.png`:** las salidas de `systemctl status lxc-net` y de `ip -br addr show lxcbr0`.
:::

## 1.2 Preparar el anfitrión

> **Lee antes:** §3.3.3 y §3.6.

Son las dos comprobaciones de `preparar_anfitrion`.

**La RED 3.** LXC usa 10.0.3.0/24, que es también la RED 3 del laboratorio
(prácticas 2 y 3). Con el laboratorio desplegado, el anfitrión tendría dos
caminos para la misma red. Sólo debe aparecer la ruta de `lxcbr0`:

```{.bash .lxc}
ip route | grep 10.0.3.0
```

```
$ ip route | grep 10.0.3.0
10.0.3.0/24 dev lxcbr0 proto kernel scope link src 10.0.3.1 linkdown
```

**El cortafuegos de Docker.** Docker pone en `DROP` la política de reenvío del
cortafuegos (`FORWARD`), de modo que el tráfico de los contenedores LXC hacia
Internet se descartaría. Para las reglas propias, Docker reserva la cadena
`DOCKER-USER`; en ella se acepta el tráfico de `lxcbr0`:

```{.bash .lxc}
sudo iptables -L DOCKER-USER -n
sudo iptables -I DOCKER-USER -i lxcbr0 -j ACCEPT
sudo iptables -I DOCKER-USER -o lxcbr0 -j ACCEPT
sudo iptables -L DOCKER-USER -n -v
```

Salida esperada:

```
$ sudo iptables -L DOCKER-USER -n -v
Chain DOCKER-USER (1 references)
 pkts bytes target     prot opt in     out     source               destination
    0     0 ACCEPT     all  --  *      lxcbr0  0.0.0.0/0            0.0.0.0/0
    0     0 ACCEPT     all  --  lxcbr0 *       0.0.0.0/0            0.0.0.0/0
```

`-I` inserta la regla al principio de la cadena; `-i` y `-o` son la interfaz de
entrada y la de salida. Estas reglas se pierden al reiniciar el PC. Para que
vuelvan solas en cada arranque, el script crea una unidad de systemd que las
pone después de arrancar Docker y la red de LXC. A mano es lo mismo:

```{.bash .lxc}
sudo tee /etc/systemd/system/lxc-docker-user.service >/dev/null <<'FIN'
[Unit]
Description=Permite el tráfico de lxcbr0 en el cortafuegos de Docker
After=docker.service lxc-net.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'for s in -i -o; do iptables -C DOCKER-USER $$s lxcbr0 -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER $$s lxcbr0 -j ACCEPT; done'

[Install]
WantedBy=multi-user.target
FIN
sudo systemctl daemon-reload
sudo systemctl enable --now lxc-docker-user.service
sudo iptables -L DOCKER-USER -n -v
```

`iptables -C` comprueba si la regla ya existe, para no duplicarla. En una
unidad de systemd, `$` tiene un significado propio, así que la variable del
bucle se escribe `$$s`; el `'FIN'` entre comillas evita que la shell la
sustituya al escribir el fichero. Las reglas siguen siendo dos, aunque ya
estuvieran puestas.

::: captura
**Captura `m1_02_docker_user.png`:** las reglas de la cadena `DOCKER-USER`.
:::

**Si falla:** `No chain/target/match by that name` quiere decir que Docker no
está en marcha. En ese caso no hace falta ninguna regla.

**Si no aparece la ruta de `lxcbr0`** (`ip route | grep 10.0.3.0` no muestra
nada, ni siquiera después de arrancar el contenedor en el paso 1.3): en algunos
equipos NetworkManager adopta el puente (`nmcli device status` lo muestra como
`connected (externally)`) y la ruta desaparece. El contenedor recibe dirección,
pero el anfitrión le enviaría los paquetes por su router de casa
(`ip route get 10.0.3.50` dice `via ... dev enp...`). Se le dice a
NetworkManager que no gestione las interfaces de LXC y se repone la ruta:

```{.bash .lxc}
printf '[keyfile]\nunmanaged-devices=interface-name:lxcbr0;interface-name:veth*\n' | sudo tee /etc/NetworkManager/conf.d/lxc.conf
sudo systemctl reload NetworkManager
sudo ip route add 10.0.3.0/24 dev lxcbr0 proto kernel scope link src 10.0.3.1
ip route get 10.0.3.50
```

Ahora `ip route get` debe decir `dev lxcbr0`. El fichero de configuración se
conserva al reiniciar.

## 1.3 Crear y arrancar el contenedor

> **Lee antes:** §3.3.4.

```{.bash .lxc}
sudo lxc-create -n web1 -t download -- --dist ubuntu --release jammy --arch amd64
sudo lxc-ls -f
sudo lxc-start -n web1
sudo lxc-ls -f
```

| Parte | Significado |
|---|---|
| `-n web1` | Nombre del contenedor |
| `-t download` | Plantilla que descarga una imagen ya preparada del servidor de imágenes de LXC |
| `--` | Lo que sigue son opciones de la plantilla, no de `lxc-create` |
| `--dist ubuntu --release jammy --arch amd64` | Ubuntu 22.04 (*jammy*) para PC de 64 bits |

La primera vez descarga la imagen, lo que tarda unos minutos; después usa la
copia guardada en `/var/cache/lxc`. El sistema de ficheros del contenedor queda
en `/var/lib/lxc/web1/rootfs` y su configuración en `/var/lib/lxc/web1/config`.

Salida esperada (orientativa):

```
$ sudo lxc-create -n web1 -t download -- --dist ubuntu --release jammy --arch amd64
Downloading the image index
Downloading the rootfs
Downloading the metadata
The image cache is now ready
Unpacking the rootfs
---
You just created an Ubuntu jammy amd64 (20261225_07:42) container.
...
$ sudo lxc-ls -f
NAME STATE   AUTOSTART GROUPS IPV4 IPV6 UNPRIVILEGED
web1 STOPPED 0         -      -    -    false
$ sudo lxc-start -n web1
$ sudo lxc-ls -f
NAME STATE   AUTOSTART GROUPS IPV4       IPV6 UNPRIVILEGED
web1 RUNNING 0         -      10.0.3.126 -    false
```

Si la columna `IPV4` sale vacía, espere unos segundos y repita `lxc-ls -f`: el
contenedor todavía está pidiendo dirección por DHCP.

La columna `AUTOSTART` vale 0: al reiniciar el PC, el contenedor se queda
parado. Para que arranque solo, como hace el script, se añade una línea a su
configuración:

```{.bash .lxc}
echo "lxc.start.auto = 1" | sudo tee -a /var/lib/lxc/web1/config
sudo lxc-ls -f
```

Ahora `AUTOSTART` vale 1, y el servicio `lxc` del anfitrión lo arrancará en
cada inicio. Para ver cómo se conecta a
la red:

```{.bash .lxc}
sudo cat /var/lib/lxc/web1/config
ip -br link | grep veth
```

En la configuración, `lxc.net.0.type = veth` y `lxc.net.0.link = lxcbr0`: la
interfaz `eth0` del contenedor es un extremo de un par veth, cuyo otro extremo
(`vethXXXXXX` en el anfitrión) está conectado al puente `lxcbr0`.

::: captura
**Captura `m1_03_lxc_create.png`:** el final de `lxc-create` y `lxc-ls -f` con el contenedor en marcha y su dirección.
:::

**Si falla:** si el contenedor no arranca, `sudo lxc-start -n web1 -l DEBUG -o
/tmp/web1.log` deja en ese fichero el detalle del error. Si más adelante
`lxc-attach` dice `Failed to get init pid`, el contenedor está parado (por
ejemplo, después de reiniciar el PC sin `lxc.start.auto`): se arranca con
`sudo lxc-start -n web1`.

## 1.4 Entrar en el contenedor

> **Lee antes:** §2.2 y §3.3.2 (la función `dentro`).

```{.bash .interactivo}
sudo lxc-attach -n web1 --clear-env --keep-var TERM
```

Aparece el prompt `root@web1:/#`: es una shell de root **dentro** del
contenedor. `--clear-env` evita que entren las variables del anfitrión (por
ejemplo `LANG=es_ES.UTF-8`, un idioma que el contenedor no tiene y que haría que
`apt` mostrara avisos), y `--keep-var TERM` conserva el tipo de terminal para
que funcionen `clear` o `nano`.

Dentro del contenedor:

```{.bash .dentro}
head -2 /etc/os-release
hostname
ip -br addr
ip route
ps -ef | head -4
getent hosts github.com
```

Salida esperada (orientativa):

```
root@web1:/# head -2 /etc/os-release
PRETTY_NAME="Ubuntu 22.04.5 LTS"
NAME="Ubuntu"
root@web1:/# hostname
web1
root@web1:/# ip -br addr
lo               UNKNOWN        127.0.0.1/8 ::1/128
eth0@if7         UP             10.0.3.126/24 fe80::216:3eff:fe5a:1b2c/64
root@web1:/# ip route
default via 10.0.3.1 dev eth0 proto dhcp src 10.0.3.126 metric 100
...
root@web1:/# ps -ef | head -4
UID          PID    PPID  C STIME TTY          TIME CMD
root           1       0  0 10:00 ?        00:00:00 /sbin/init
root          50       1  0 10:00 ?        00:00:00 /lib/systemd/systemd-journald
...
```

Tres cosas en las que fijarse:

- El proceso 1 es `/sbin/init` (systemd): el contenedor arranca un sistema
  operativo completo, con sus servicios. En Docker, en cambio, el proceso 1 es
  la propia aplicación (se verá en el paso 2.7).
- Tiene su propio nombre (`web1`), sus interfaces y su tabla de rutas: son los
  namespaces `uts` y `net` (§2.2).
- Su puerta de enlace es 10.0.3.1, la dirección del anfitrión en `lxcbr0`.

::: captura
**Captura `m1_04_dentro.png`:** las órdenes anteriores ejecutadas dentro del contenedor.
:::

Siga dentro del contenedor para el paso siguiente.

## 1.5 Instalar Node.js 22 y el servidor

> **Lee antes:** §3.3.5.

Dentro del contenedor:

```{.bash .dentro}
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl ca-certificates git
apt-cache policy nodejs | head -3
```

`apt-cache policy` muestra que Ubuntu 22.04 ofrece Node.js 12, demasiado
antiguo. Se instala Node.js 22 desde el repositorio de NodeSource:

```{.bash .dentro}
curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
apt-get install -y nodejs
node -v
npm -v
```

`node -v` debe mostrar `v22.` seguido del resto de la versión. Ahora el
servidor, con un usuario de sistema sin privilegios para ejecutarlo:

```{.bash .dentro}
useradd --system --create-home nodeapp
git clone --depth 1 https://github.com/gisai/SSR-master-server.git /opt/ssr-master-server
cd /opt/ssr-master-server
cat package.json
npm install --omit=dev --no-audit --no-fund
mkdir -p public/logs
chown -R nodeapp:nodeapp /opt/ssr-master-server
```

`package.json` define `"start": "nodemon ./bin/www"`. Antes de crear el
servicio, conviene ver por qué el script no usa `npm start`:

```{.bash .dentro}
node bin/www
```

```
root@web1:/opt/ssr-master-server# node bin/www
Server is running
Port 3000 is already in use
```

`bin/www` carga `app.js`, que ya abre el puerto 3000 (`Server is running`), y
después intenta abrirlo otra vez: error `EADDRINUSE`. `npm start` falla incluso
antes, porque `nodemon` no está instalado (`sh: 1: nodemon: not found`). La
solución es lanzar directamente `app.js`:

```{.bash .interactivo}
node app.js
```

Muestra `Server is running` y se queda en primer plano. Desde **otra terminal
del anfitrión**, compruebe que responde, con la dirección que mostró
`lxc-ls -f`:

```{.bash .interactivo}
curl -s http://10.0.3.126:3000/ | grep -i title
```

```
$ curl -s http://10.0.3.126:3000/ | grep -i title
    <title>Data-Logger</title>
```

Vuelva a la terminal del contenedor y pare el servidor con Ctrl+C.

::: captura
**Captura `m1_05_node.png`:** `node -v`, el error de `node bin/www` y `node app.js` en marcha.
:::

## 1.6 Convertirlo en un servicio de systemd

> **Lee antes:** §3.3.5 (la unidad `ssr-server.service`).

Dentro del contenedor:

```{.bash .dentro}
cat > /etc/systemd/system/ssr-server.service <<'EOF'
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
EOF
systemctl daemon-reload
systemctl enable --now ssr-server
systemctl status ssr-server --no-pager
ss -ltnp | grep 3000
```

| Orden | Qué hace |
|---|---|
| `systemctl daemon-reload` | systemd vuelve a leer los ficheros de unidad y así conoce el nuevo |
| `systemctl enable --now ssr-server` | Lo habilita para cada arranque (`enable`) y lo arranca ya (`--now`) |
| `ss -ltnp` | Puertos TCP en escucha (`-lt`), en números (`-n`) y con el proceso de cada uno (`-p`) |

Salida esperada (orientativa):

```
root@web1:/opt/ssr-master-server# systemctl status ssr-server --no-pager
● ssr-server.service - SSR-master-server (Node.js) en LXC
     Loaded: loaded (/etc/systemd/system/ssr-server.service; enabled; vendor preset: enabled)
     Active: active (running) since ...
   Main PID: 1234 (node)
...
... systemd[1]: Started SSR-master-server (Node.js) en LXC.
... node[1234]: Server is running
root@web1:/opt/ssr-master-server# ss -ltnp | grep 3000
LISTEN 0      511                *:3000            *:*    users:(("node",pid=1234,fd=18))
```

Dos experimentos para ver qué aporta systemd. El primero, matar el proceso:

```{.bash .dentro}
pkill -9 node
sleep 2
systemctl status ssr-server --no-pager | head -5
journalctl -u ssr-server -n 6 --no-pager
```

systemd lo vuelve a arrancar (`Restart=on-failure`): el `Main PID` es otro y
`journalctl` muestra la muerte del proceso y el reinicio. El segundo, reiniciar
el contenedor entero desde el anfitrión y comprobar que el servidor arranca solo
(`enable`):

```{.bash .dentro}
exit
```

```{.bash .lxc}
sudo lxc-stop -n web1
sudo lxc-start -n web1
sleep 5
sudo lxc-attach -n web1 -- systemctl is-active ssr-server
```

Debe responder `active` (si responde `activating`, repita la última orden).

::: captura
**Captura `m1_06_servicio.png`:** `systemctl status` y `ss -ltnp` dentro del contenedor.
:::

## 1.7 Acceso desde el anfitrión

> **Lee antes:** §3.4 y §3.5.

```{.bash .lxc}
sudo lxc-info -n web1
IP=$(sudo lxc-info -n web1 -iH | grep -m1 -E '^[0-9]+\.')
echo $IP
curl -s http://${IP}:3000/ | grep -i title
curl -s "http://${IP}:3000/record?id_nodo=web1&temperatura=21&humedad=40&co2=400&volatiles=10"
```

`lxc-info -iH` da sólo las direcciones IP (`-i`), sin texto alrededor (`-H`), y
`grep` se queda con la primera IPv4, como hace la función `ip_de` del script.
`/record` es la ruta por la que los nodos sensores envían sus medidas: el
servidor las añade a un fichero CSV.

Salida esperada:

```
$ curl -s http://${IP}:3000/ | grep -i title
    <title>Data-Logger</title>
$ curl -s "http://${IP}:3000/record?id_nodo=web1&temperatura=21&humedad=40&co2=400&volatiles=10"
Saving: web1;1798299271327;21;40;400;10 in: /opt/ssr-master-server/routes/../public/logs/web1-2026-11-26.csv
```

El número es la hora en milisegundos. En el nombre del fichero, el mes sale uno
menos (11 en diciembre) porque el servidor usa `getMonth()` de JavaScript, que
cuenta los meses desde 0.

Abra también en el navegador del anfitrión `http://10.0.3.126:3000/`, con su
dirección. Debe verse así:

![](3_Practica/1_Parte/documentacion/capturas/lxc_web.png){width="70%"}

::: captura
**Captura `m1_07_navegador.png`:** la página del servidor en el navegador.
:::

## 1.8 Segunda instancia y balanceador

> **Lee antes:** §3.3.6.

El script instala cada instancia desde cero. A mano es más rápido **clonar**
`web1`, que ya lo tiene todo instalado; para copiarlo hay que pararlo:

```{.bash .lxc}
sudo lxc-stop -n web1
sudo lxc-copy -n web1 -N web2
sudo lxc-start -n web1
sudo lxc-start -n web2
sleep 5
sudo lxc-ls -f
```

`lxc-copy` copia el sistema de ficheros y la configuración, y cambia el nombre
de la máquina y la dirección MAC, así que `web2` recibe otra dirección IP. El
balanceador es un tercer contenedor con nginx:

```{.bash .lxc}
sudo lxc-create -n lb -t download -- --dist ubuntu --release jammy --arch amd64
sudo lxc-start -n lb
sleep 5
sudo lxc-ls -f
```

```{.bash .interactivo}
sudo lxc-attach -n lb --clear-env --keep-var TERM
```

Dentro de `lb`, instale nginx y escriba su configuración **con las direcciones
de `web1` y `web2`** que ha mostrado `lxc-ls -f`:

```{.bash .dentro}
apt-get update
apt-get install -y nginx
cat > /etc/nginx/sites-available/default <<'EOF'
upstream ssr {
    server 10.0.3.126:3000;
    server 10.0.3.127:3000;
}
server {
    listen 80;
    location / {
        proxy_pass http://ssr;
        add_header X-Instancia $upstream_addr;
    }
}
EOF
nginx -t
systemctl reload nginx
exit
```

`upstream` agrupa los servidores, y nginx reparte las peticiones entre ellos por
turnos (*round robin*). `add_header X-Instancia $upstream_addr` añade a cada
respuesta una cabecera con el servidor que la ha atendido. `nginx -t` comprueba
la sintaxis antes de recargar.

Desde el anfitrión, seis peticiones al balanceador (`-D -` muestra las cabeceras
de la respuesta):

```{.bash .lxc}
LB=$(sudo lxc-info -n lb -iH | grep -m1 -E '^[0-9]+\.')
for i in 1 2 3 4 5 6; do curl -s -D - -o /dev/null http://${LB}/ | grep -i x-instancia; done
```

Salida esperada:

```
X-Instancia: 10.0.3.126:3000
X-Instancia: 10.0.3.127:3000
X-Instancia: 10.0.3.126:3000
...
```

::: captura
**Captura `m1_08_balanceador.png`:** `lxc-ls -f` con los tres contenedores y el reparto de las peticiones.
:::

**Si falla:** `502 Bad Gateway` quiere decir que nginx no llega a alguna de las
instancias: revise las direcciones del `upstream` y que el servicio esté activo
en las dos.

## 1.9 Limpieza y comparación con el script

> **Lee antes:** §3.3.7 y §3.4.

```{.bash .lxc}
sudo lxc-stop -n lb
sudo lxc-stop -n web2
sudo lxc-stop -n web1
sudo lxc-destroy -n lb
sudo lxc-destroy -n web2
sudo lxc-destroy -n web1
sudo lxc-ls -f
```

Ahora lo mismo con el script:

```{.bash .lxc}
cd ~/AGR/3_Practica/1_Parte/codigo
sudo ./desplegar_lxc.sh crear -n 2
sudo ./desplegar_lxc.sh probar
```

| Función del script | Paso de esta guía |
|---|---|
| `preparar_anfitrion` | 1.1 y 1.2 (NetworkManager, ruta y unidad de systemd) |
| `crear_contenedor` y `esperar_red` | 1.3 (con `lxc.start.auto`) |
| `dentro` | 1.4 (`lxc-attach --clear-env`) |
| `instalar_web` | 1.5 y 1.6 |
| `esperar_web` | 1.7 |
| `crear_balanceador` | 1.8 |
| `cmd_probar` | Las comprobaciones con `curl` de 1.7 y 1.8 |
| `cmd_destruir` | 1.9 |

::: captura
**Captura `m1_09_script.png`:** la salida de `desplegar_lxc.sh probar`.
:::

Antes de pasar a Docker, borre los contenedores y pare la red de LXC, que usa
las mismas direcciones que la RED 3 del laboratorio:

```{.bash .lxc}
sudo ./desplegar_lxc.sh destruir
sudo systemctl stop lxc-net
ip -br addr show lxcbr0
```

`destruir` borra también la unidad `lxc-docker-user.service` del paso 1.2 y
sus reglas. `ip` debe responder `Device "lxcbr0" does not exist`. Al reiniciar
el PC, `lxc-net` vuelve a arrancar: si `lxcbr0` tiene la ruta de 10.0.3.0/24,
`despliegue.py` de la parte 2 se niega a desplegar y pide pararla. Para volver
a la parte 1 basta con `sudo systemctl start lxc-net`.

# 2. Parte 2: la red del laboratorio con Docker, a mano

> **Lee antes:** §4.1 (Docker, FRR y fluentd), §4.2 (plan de numeración) y §4.3
> (tablas de rutas).

![](3_Practica/documentacion/entregables/src/img/topologia_docker.png){width="75%"}

Se construye, contenedor a contenedor, la misma red que genera `despliegue.py`:

| Paso | Qué se crea | Con qué |
|---|---|---|
| 2.2 | Las 9 redes, una por segmento del plano | `docker network create` |
| 2.3 | fluentd, que recoge los registros | `docker run` |
| 2.4 y 2.5 | Los 4 routers, con FRR y rutas estáticas | ficheros de configuración y `docker run` |
| 2.7 | El servidor web, desde un `Dockerfile` | `docker build` y `docker run` |
| 2.8 | Los 4 PCs | `docker run` |
| 2.9 | El anfitrión como PC Profesor | `ip route` |

## 2.1 Carpeta de trabajo e imágenes

> **Lee antes:** §4.1.1.

Todo se hace en una carpeta propia, fuera del repositorio, para no mezclarlo con
los ficheros que genera el script:

```{.bash .docker}
mkdir -p ~/lab3103-a-mano
cd ~/lab3103-a-mano
docker pull frrouting/frr:v8.4.1
docker pull fluent/fluentd:v1.19-2
docker pull alpine:3.20
docker pull node:22-alpine
docker images
```

Las imágenes llevan una versión fija para que el resultado sea siempre el mismo.
**Todas las órdenes de esta parte se ejecutan desde `~/lab3103-a-mano`.**

## 2.2 Las nueve redes

> **Lee antes:** §4.2.1, §4.2.3 (por qué /29) y §4.2.4 (el anfitrión como PC
> Profesor).

Primero, la red del PC Profesor, la única en la que el anfitrión tiene
dirección:

```{.bash .docker}
docker network create --driver bridge \
  --subnet 10.200.0.0/30 --gateway 10.200.0.2 \
  -o com.docker.network.bridge.name=dk-prof \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected \
  lab3103-prof
```

| Opción | Significado |
|---|---|
| `--driver bridge` | Red local: un puente de Linux en el anfitrión. Es el valor por defecto |
| `--subnet 10.200.0.0/30` | Las direcciones de la red |
| `--gateway 10.200.0.2` | La dirección que Docker pone al puente, es decir, al anfitrión. Aquí es la del PC Profesor |
| `-o com.docker.network.bridge.name=dk-prof` | Nombre del puente en Linux (si no, Docker inventa uno, como `br-3f2a1c...`) |
| `-o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected` | Desactiva una protección de Docker 28 que rompe el encaminamiento (se explica abajo) |
| `lab3103-prof` | Nombre de la red en Docker |

Las otras ocho llevan además `inhibit_ipv4`. Docker reserva la dirección de la
puerta de enlace (la .6 de los enlaces /29 y la .254 de las redes /24), pero
**no se la pone** al puente: el anfitrión no está en esas redes y tiene que
llegar a ellas a través de los routers.

Todas llevan también `nat-unprotected` (§4.5.1). Desde la versión 28, Docker
descarta los paquetes dirigidos a la dirección de un contenedor que no llegan
por el puente de su red. Es justo lo que hacen los routers: un ping de RA a
10.2.0.1 (RB en el enlace con RC) llega a RB por `dk-ab`, no por `dk-bc`, y sin
esta opción se descartaría. Con Docker anterior al 28 la opción no hace falta y
se ignora.

```{.bash .docker}
docker network create --subnet 10.100.0.0/24 --gateway 10.100.0.254 \
  -o com.docker.network.bridge.name=dk-srv \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-srv
docker network create --subnet 10.1.0.0/29 --gateway 10.1.0.6 \
  -o com.docker.network.bridge.name=dk-ab \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-ab
docker network create --subnet 10.2.0.0/29 --gateway 10.2.0.6 \
  -o com.docker.network.bridge.name=dk-bc \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-bc
docker network create --subnet 10.3.0.0/29 --gateway 10.3.0.6 \
  -o com.docker.network.bridge.name=dk-bd \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-bd
docker network create --subnet 10.0.1.0/24 --gateway 10.0.1.254 \
  -o com.docker.network.bridge.name=dk-red1 \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-red1
docker network create --subnet 10.0.2.0/24 --gateway 10.0.2.254 \
  -o com.docker.network.bridge.name=dk-red2 \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-red2
docker network create --subnet 10.0.3.0/24 --gateway 10.0.3.254 \
  -o com.docker.network.bridge.name=dk-red3 \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-red3
docker network create --subnet 10.0.4.0/24 --gateway 10.0.4.254 \
  -o com.docker.network.bridge.name=dk-red4 \
  -o com.docker.network.bridge.inhibit_ipv4=true \
  -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected lab3103-red4
```

Comprobación:

```{.bash .docker}
docker network ls --filter name=lab3103
docker network inspect lab3103-ab --format '{{json .IPAM.Config}} {{json .Options}}'
ip -br addr show type bridge
```

Salida esperada:

```
$ docker network ls --filter name=lab3103
NETWORK ID     NAME           DRIVER    SCOPE
84fac52f597f   lab3103-ab     bridge    local
3f233137ab52   lab3103-bc     bridge    local
31de3d69d7e3   lab3103-bd     bridge    local
a06a2f5ee156   lab3103-prof   bridge    local
a0815cf11174   lab3103-red1   bridge    local
0950dc1cc887   lab3103-red2   bridge    local
89f0edd49881   lab3103-red3   bridge    local
f154dac61034   lab3103-red4   bridge    local
098f3110a012   lab3103-srv    bridge    local
$ docker network inspect lab3103-ab --format '{{json .IPAM.Config}} {{json .Options}}'
[{"Subnet":"10.1.0.0/29","Gateway":"10.1.0.6"}] {"com.docker.network.bridge.gateway_mode_ipv4":"nat-unprotected","com.docker.network.bridge.inhibit_ipv4":"true","com.docker.network.bridge.name":"dk-ab"}
$ ip -br addr show type bridge
docker0          DOWN           172.17.0.1/16
dk-prof          DOWN           10.200.0.2/30
dk-srv           DOWN
dk-ab            DOWN
dk-bc            DOWN
dk-bd            DOWN
dk-red1          DOWN
dk-red2          DOWN
dk-red3          DOWN
dk-red4          DOWN
```

Sólo `dk-prof` tiene dirección. Los puentes están `DOWN` porque todavía no hay
ningún contenedor conectado.

::: captura
**Captura `m2_01_redes.png`:** `docker network ls` e `ip -br addr show type bridge`.
:::

**Si falla:** `Pool overlaps with other one on this address space` indica que ya
existe una red de Docker con esas direcciones (la de la práctica 2 o restos de
una prueba anterior): búsquela con `docker network ls` y bórrela con `docker
network rm`. Si algún puente distinto de `dk-prof` tuviera dirección (algunas
versiones antiguas de Docker ignoran `inhibit_ipv4`), quítela a mano, por
ejemplo con `sudo ip addr del 10.1.0.6/29 dev dk-ab`.

## 2.3 fluentd

> **Lee antes:** §4.1.3, §4.5.4 y §4.7.1.

fluentd se arranca el primero porque los routers y el servidor le envían su
salida desde que arrancan. Su configuración y la carpeta donde guardará los
datos:

```{.bash .docker}
mkdir -p fluentd logs
chmod 777 logs
cat > fluentd/fluent.conf <<'EOF'
# fluent.conf - Recogida de registros del laboratorio (generado por despliegue.py)
# Los contenedores envían su salida con el logging driver "fluentd" de Docker.
<source>
  @type forward
  port 24224
  bind 0.0.0.0
</source>

# Free Range Routing de cada router -> /fluentd/log/frr/<router>.<fecha>.log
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

# Servidor web -> /fluentd/log/web/<contenedor>.<fecha>.log
<match web.**>
  @type file
  path /fluentd/log/web/${tag[1]}
  append true
  <buffer tag,time>
    @type file
    path /fluentd/log/buffer/web
    timekey 1d
    timekey_wait 10s
    flush_mode interval
    flush_interval 5s
  </buffer>
</match>
EOF
```

El fichero es idéntico al que genera el script, comentarios incluidos, para
poder compararlos en el paso 2.13. `logs/` tiene permisos 777 porque dentro del
contenedor fluentd escribe con su propio usuario (uid 999), que no es el suyo.

```{.bash .docker}
docker run -d --name fluentd --restart unless-stopped \
  -p 127.0.0.1:24224:24224 -p 127.0.0.1:24224:24224/udp \
  -v "$PWD/fluentd/fluent.conf:/fluentd/etc/fluent.conf:ro" \
  -v "$PWD/logs:/fluentd/log" \
  fluent/fluentd:v1.19-2
```

| Opción | Significado |
|---|---|
| `-d` | En segundo plano |
| `--restart unless-stopped` | Docker lo vuelve a arrancar si termina o al reiniciar el PC, salvo que lo haya parado usted |
| `-p 127.0.0.1:24224:24224` | Publica el puerto 24224 (el protocolo *forward* de fluentd) sólo en el propio anfitrión, por TCP y por UDP |
| `-v ...fluent.conf:/fluentd/etc/fluent.conf:ro` | Monta nuestra configuración donde la busca la imagen, en sólo lectura |
| `-v .../logs:/fluentd/log` | Lo que fluentd escribe en `/fluentd/log` aparece en nuestra carpeta `logs/` |

Comprobación (`sleep 5` le da tiempo a arrancar):

```{.bash .docker}
sleep 5
docker logs fluentd | tail -3
ss -ltn | grep 24224
```

Salida esperada:

```
$ docker logs fluentd | tail -3
2026-12-26 15:19:39 +0000 [info]: #0 starting fluentd worker pid=27 ppid=8 worker=0
2026-12-26 15:19:39 +0000 [info]: #0 listening port port=24224 bind="0.0.0.0"
2026-12-26 15:19:39 +0000 [info]: #0 fluentd worker is now running worker=0
$ ss -ltn | grep 24224
LISTEN 0      4096       127.0.0.1:24224      0.0.0.0:*
```

::: captura
**Captura `m2_02_fluentd.png`:** el registro de fluentd escuchando en el puerto 24224.
:::

## 2.4 La configuración de los routers

> **Lee antes:** §4.1.2 y §4.5.2.

Cada router usa tres ficheros: su propio `frr.conf`, con las rutas estáticas, y
dos comunes a todos, `vtysh.conf` y `arranque.sh`. Las rutas son las de la
tabla de §4.3: RC y RD sólo tienen una ruta por defecto hacia RB, y RB
conoce las cuatro redes de los PCs y envía todo lo demás a RA. RA tiene una
ruta por cada red que está detrás de RB y ninguna por defecto, para que un
destino de fuera del laboratorio no rebote entre RA y RB (§4.3.3).

```{.bash .docker}
mkdir -p routers/ra routers/rb routers/rc routers/rd
cat > routers/ra/frr.conf <<'EOF'
frr defaults traditional
hostname RA
service integrated-vtysh-config
log file /var/log/frr/frr.log informational
log timestamp precision 3
!
ip route 10.0.1.0/24 10.1.0.2
ip route 10.0.2.0/24 10.1.0.2
ip route 10.0.3.0/24 10.1.0.2
ip route 10.0.4.0/24 10.1.0.2
ip route 10.2.0.0/29 10.1.0.2
ip route 10.3.0.0/29 10.1.0.2
!
line vty
!
EOF
cat > routers/rb/frr.conf <<'EOF'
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
EOF
cat > routers/rc/frr.conf <<'EOF'
frr defaults traditional
hostname RC
service integrated-vtysh-config
log file /var/log/frr/frr.log informational
log timestamp precision 3
!
ip route 0.0.0.0/0 10.2.0.1
!
line vty
!
EOF
cat > routers/rd/frr.conf <<'EOF'
frr defaults traditional
hostname RD
service integrated-vtysh-config
log file /var/log/frr/frr.log informational
log timestamp precision 3
!
ip route 0.0.0.0/0 10.3.0.1
!
line vty
!
EOF
```

Los dos ficheros comunes:

```{.bash .docker}
echo "service integrated-vtysh-config" > routers/vtysh.conf
cat > routers/arranque.sh <<'EOF'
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
EOF
ls -R routers
```

Qué hace `arranque.sh`, línea a línea:

1. `ip route del default`: quita la ruta por defecto que Docker pone hacia la
   puerta de enlace de la red, una dirección que nadie tiene. La ruta por
   defecto buena la instala FRR.
2. Prepara el fichero de registro de FRR.
3. Arranca FRR en segundo plano (`docker-start` lanza `watchfrr`, que arranca
   `zebra` y `staticd`).
4. Espera a que `vtysh` responda y aplica la configuración de `frr.conf`
   (`vtysh -b`).
5. `exec tail -F` del registro: lo que escribe FRR sale por la salida estándar
   del contenedor, que Docker envía a fluentd. Además, `tail` sustituye a la
   shell y mantiene vivo el contenedor.

## 2.5 Arrancar los routers

> **Lee antes:** §4.5.1 (el servicio `ra` del Compose y la tabla de sus campos)
> y §4.2.5.

RA, con todas las opciones a la vista:

```{.bash .docker}
docker run -d --name ra --hostname ra --restart unless-stopped \
  --network name=lab3103-srv,ip=10.100.0.1 \
  --network name=lab3103-ab,ip=10.1.0.1 \
  --network name=lab3103-prof,ip=10.200.0.1 \
  --cap-add NET_ADMIN --cap-add NET_RAW --cap-add SYS_ADMIN \
  --sysctl net.ipv4.ip_forward=1 \
  --sysctl net.ipv4.conf.all.rp_filter=0 \
  --sysctl net.ipv4.conf.default.rp_filter=0 \
  -v "$PWD/routers/ra/frr.conf:/etc/frr/frr.conf" \
  -v "$PWD/routers/vtysh.conf:/etc/frr/vtysh.conf:ro" \
  -v "$PWD/routers/arranque.sh:/arranque.sh:ro" \
  --log-driver fluentd \
  --log-opt fluentd-address=127.0.0.1:24224 \
  --log-opt fluentd-async=true \
  --log-opt tag=frr.ra \
  --entrypoint /sbin/tini \
  frrouting/frr:v8.4.1 -- /bin/sh /arranque.sh
```

| Opción | Para qué |
|---|---|
| `--name ra --hostname ra` | Nombre del contenedor y nombre de la máquina dentro de él |
| `--network name=...,ip=...` (tres veces) | Lo conecta a cada red con una dirección fija. Cada red es una interfaz del router |
| `--cap-add NET_ADMIN` | Permite cambiar rutas e interfaces: zebra instala las rutas en el kernel |
| `--cap-add NET_RAW` | Sockets crudos, para `ping` y `traceroute` |
| `--cap-add SYS_ADMIN` | Algunas operaciones de FRR la necesitan (zebra con namespaces de red) |
| `--sysctl net.ipv4.ip_forward=1` | Reenvía paquetes de una interfaz a otra: es lo que lo convierte en router |
| `--sysctl ...rp_filter=0` | Desactiva el filtro de camino inverso, que podría descartar paquetes legítimos |
| `-v ...` | Monta los tres ficheros del paso anterior (`:ro` es sólo lectura) |
| `--log-driver fluentd` | Docker envía la salida estándar del contenedor a fluentd |
| `--log-opt fluentd-address=127.0.0.1:24224` | Dónde está fluentd. Quien envía es el demonio de Docker, que se ejecuta en el anfitrión: por eso es 127.0.0.1 |
| `--log-opt fluentd-async=true` | Si fluentd no responde, el contenedor arranca igualmente y Docker reintenta el envío |
| `--log-opt tag=frr.ra` | Etiqueta de los registros. `fluent.conf` la usa para elegir el fichero (`frr/ra...`) |
| `--entrypoint /sbin/tini` | Proceso 1 del contenedor: recoge los procesos huérfanos y reenvía las señales |
| `-- /bin/sh /arranque.sh` | Lo que ejecuta `tini`: nuestro script de arranque |

Los otros tres routers sólo cambian en el nombre y en las redes. Para no repetir
dieciocho líneas por router, se define una función de la shell con las partes
que cambian (vale igual en bash que en zsh):

```{.bash .docker}
arrancar_router() {
  docker run -d --name $1 --hostname $1 --restart unless-stopped \
    --network name=lab3103-$2,ip=$3 \
    --network name=lab3103-$4,ip=$5 \
    --network name=lab3103-$6,ip=$7 \
    --cap-add NET_ADMIN --cap-add NET_RAW --cap-add SYS_ADMIN \
    --sysctl net.ipv4.ip_forward=1 \
    --sysctl net.ipv4.conf.all.rp_filter=0 \
    --sysctl net.ipv4.conf.default.rp_filter=0 \
    -v "$PWD/routers/$1/frr.conf:/etc/frr/frr.conf" \
    -v "$PWD/routers/vtysh.conf:/etc/frr/vtysh.conf:ro" \
    -v "$PWD/routers/arranque.sh:/arranque.sh:ro" \
    --log-driver fluentd \
    --log-opt fluentd-address=127.0.0.1:24224 \
    --log-opt fluentd-async=true \
    --log-opt tag=frr.$1 \
    --entrypoint /sbin/tini \
    frrouting/frr:v8.4.1 -- /bin/sh /arranque.sh
}
arrancar_router rb ab 10.1.0.2 bc 10.2.0.1 bd 10.3.0.1
arrancar_router rc bc 10.2.0.2 red1 10.0.1.1 red2 10.0.2.1
arrancar_router rd bd 10.3.0.2 red3 10.0.3.1 red4 10.0.4.1
```

Comprobación, después de dar unos segundos a FRR para arrancar. `2>&1` junta
la salida de errores, por donde FRR escribe algunos avisos al arrancar, para que
`tail` la recorte también:

```{.bash .docker}
sleep 5
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
docker logs rb 2>&1 | tail -3
docker exec rb ip -br addr
```

Salida esperada:

```
$ docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
NAMES     IMAGE                    STATUS
rd        frrouting/frr:v8.4.1     Up 12 seconds
rc        frrouting/frr:v8.4.1     Up 12 seconds
rb        frrouting/frr:v8.4.1     Up 12 seconds
ra        frrouting/frr:v8.4.1     Up 13 seconds
fluentd   fluent/fluentd:v1.19-2   Up 29 seconds
$ docker logs rb 2>&1 | tail -3
2026/12/26 15:19:54 WATCHFRR: [KWE5Q-QNGFC] all daemons up, doing startup-complete notify
2026/12/26 15:19:54.880 ZEBRA: [VTVCM-Y2NW3] Configuration Read in Took: 00:00:00
2026/12/26 15:19:54.880 STATIC: [VTVCM-Y2NW3] Configuration Read in Took: 00:00:00
$ docker exec rb ip -br addr
lo               UNKNOWN        127.0.0.1/8
eth0@if127       UP             10.3.0.1/29
eth1@if128       UP             10.1.0.2/29
eth2@if129       UP             10.2.0.1/29
```

`docker logs` funciona aunque el driver sea fluentd, porque Docker guarda
además una copia local (*dual logging*). Al principio del registro pueden salir
avisos como `Cannot stop zebra: pid file not found`: `watchfrr` arranca cada
demonio con una orden de reinicio, que antes intenta parar uno que todavía no
existe. Son inofensivos. Fíjese en que las interfaces no siguen
el orden de las `--network`: en esta ejecución, `eth0` de RB es el enlace con
RD, y en otra puede ser distinto. Por eso las rutas de FRR usan direcciones y no
nombres de interfaz (§4.2.5).

::: captura
**Captura `m2_03_routers.png`:** `docker ps` con los cinco contenedores y el registro de arranque de RB.
:::

**Si falla:**

- `Conflict. The container name "/ra" is already in use`: queda un contenedor de
  una prueba anterior. Bórrelo con `docker rm -f ra` y repita.
- Docker anterior a la versión 25 no admite varias `--network` con `ip=` en
  `docker run`. En ese caso, cree el contenedor con la primera red (`docker
  create` con las mismas opciones), añada las demás con `docker network connect
  --ip 10.1.0.1 lab3103-ab ra` y arránquelo con `docker start ra`.

## 2.6 Dentro de un router: vtysh

> **Lee antes:** §4.1.2 y §4.3.

```{.bash .interactivo}
docker exec -it rb vtysh
```

Se abre la consola de FRR, con el prompt `rb#` (FRR toma el nombre del
contenedor). Dentro de `vtysh`:

```{.bash .vtysh}
show ip route
show interface brief
show running-config
exit
```

Salida esperada de la primera orden (se omite la leyenda de códigos):

```
rb# show ip route
...
S>* 0.0.0.0/0 [1/0] via 10.1.0.1, eth1, weight 1, 00:00:12
S>* 10.0.1.0/24 [1/0] via 10.2.0.2, eth2, weight 1, 00:00:12
S>* 10.0.2.0/24 [1/0] via 10.2.0.2, eth2, weight 1, 00:00:12
S>* 10.0.3.0/24 [1/0] via 10.3.0.2, eth0, weight 1, 00:00:12
S>* 10.0.4.0/24 [1/0] via 10.3.0.2, eth0, weight 1, 00:00:12
C>* 10.1.0.0/29 is directly connected, eth1, 00:00:12
C>* 10.2.0.0/29 is directly connected, eth2, 00:00:12
C>* 10.3.0.0/29 is directly connected, eth0, 00:00:12
```

| Código | Significado |
|---|---|
| `S` / `C` | Ruta estática / red directamente conectada |
| `>` | Es la ruta elegida para ese destino |
| `*` | Está instalada en el kernel (la FIB, la tabla con la que se reenvía) |
| `[1/0]` | Distancia administrativa / métrica |

FRR es el **plano de control**: decide las rutas, y zebra las instala en el
kernel, que es quien reenvía los paquetes (**plano de datos**). Se ve desde
Linux:

```{.bash .docker}
docker exec rb ip route
```

```
$ docker exec rb ip route
default nhid 12 via 10.1.0.1 dev eth1 proto 196 metric 20
10.0.1.0/24 nhid 11 via 10.2.0.2 dev eth2 proto 196 metric 20
10.0.2.0/24 nhid 11 via 10.2.0.2 dev eth2 proto 196 metric 20
10.0.3.0/24 nhid 10 via 10.3.0.2 dev eth0 proto 196 metric 20
10.0.4.0/24 nhid 10 via 10.3.0.2 dev eth0 proto 196 metric 20
10.1.0.0/29 dev eth1 proto kernel scope link src 10.1.0.2
10.2.0.0/29 dev eth2 proto kernel scope link src 10.2.0.1
10.3.0.0/29 dev eth0 proto kernel scope link src 10.3.0.1
```

`proto 196` es el código con el que zebra marca en el kernel las rutas estáticas
de FRR, y `nhid` el identificador del siguiente salto.

::: captura
**Captura `m2_04_vtysh.png`:** `show ip route` en la consola de RB.
:::

## 2.7 El servidor web

> **Lee antes:** §4.5.3.

```{.bash .docker}
mkdir -p servidor
cat > servidor/Dockerfile <<'EOF'
# Servidor web del laboratorio: SSR-master-server sobre Node.js 22
FROM node:22-alpine
RUN apk add --no-cache git
RUN git clone --depth 1 https://github.com/gisai/SSR-master-server.git /opt/ssr-master-server \
 && cd /opt/ssr-master-server \
 && npm install --omit=dev --no-audit --no-fund \
 && mkdir -p public/logs
WORKDIR /opt/ssr-master-server
EXPOSE 3000
# La ruta por defecto hacia RA se pone al arrancar (variable PASARELA).
# Se lanza "node app.js": "npm start" falla con EADDRINUSE (doble listen).
CMD ["sh", "-c", "ip route replace default via $PASARELA && exec node app.js"]
EOF
docker build -t lab3103-servidor servidor/
docker images lab3103-servidor
```

Cada instrucción del `Dockerfile` crea una capa de la imagen. La primera vez,
`docker build` tarda un par de minutos (clona el repositorio e instala los
paquetes de npm); si se repite sin cambios, usa la caché y termina enseguida.

```{.bash .docker}
docker run -d --name srv --hostname srv --restart unless-stopped \
  --network name=lab3103-srv,ip=10.100.0.11 \
  --cap-add NET_ADMIN -e PASARELA=10.100.0.1 \
  --log-driver fluentd --log-opt fluentd-address=127.0.0.1:24224 \
  --log-opt fluentd-async=true --log-opt tag=web.srv \
  lab3103-servidor
sleep 3
docker logs srv
docker exec srv ip route
docker exec srv ps
```

`-e PASARELA=10.100.0.1` crea la variable de entorno que usa el `CMD` para poner
la ruta por defecto hacia RA, y `NET_ADMIN` le permite cambiarla.

Salida esperada:

```
$ docker logs srv
Server is running
$ docker exec srv ip route
default via 10.100.0.1 dev eth0
10.100.0.0/24 dev eth0 scope link  src 10.100.0.11
$ docker exec srv ps
PID   USER     TIME  COMMAND
    1 root      0:00 node app.js
   21 root      0:00 ps
```

El proceso 1 es `node app.js`: gracias al `exec` del `CMD`, node sustituye a la
shell y recibe directamente la señal de `docker stop`. Compárelo con el
`/sbin/init` del contenedor LXC (paso 1.4).

::: captura
**Captura `m2_05_servidor.png`:** el final de `docker build` y las tres comprobaciones del servidor.
:::

## 2.8 Los PCs

> **Lee antes:** §4.2.2.

```{.bash .docker}
for n in 1 2 3 4; do
  docker run -d --name pc$n --hostname pc$n --restart unless-stopped \
    --network name=lab3103-red$n,ip=10.0.$n.10 \
    --cap-add NET_ADMIN --cap-add NET_RAW \
    alpine:3.20 sh -c "ip route replace default via 10.0.$n.1 && exec sleep infinity"
done
docker exec pc1 ip route
docker exec pc1 traceroute -n 10.0.2.10
```

Docker les pone una ruta por defecto hacia la puerta de enlace de su red
(10.0.1.254 en la RED 1), una dirección que nadie tiene por `inhibit_ipv4`.
`ip route replace` la cambia por la del router (RC o RD). `sleep infinity` sólo
mantiene vivo el contenedor.

Salida esperada:

```
$ docker exec pc1 ip route
default via 10.0.1.1 dev eth0
10.0.1.0/24 dev eth0 scope link  src 10.0.1.10
$ docker exec pc1 traceroute -n 10.0.2.10
traceroute to 10.0.2.10 (10.0.2.10), 30 hops max, 46 byte packets
 1  10.0.1.1  0.005 ms  0.002 ms  0.001 ms
 2  10.0.2.10  0.001 ms  0.001 ms  0.001 ms
```

PC1 llega a PC2 a través de RC, sin pasar por RB: las dos redes cuelgan del mismo
router.

::: captura
**Captura `m2_06_pcs.png`:** la tabla de rutas de PC1 y el `traceroute` a PC2.
:::

## 2.9 El anfitrión como PC Profesor

> **Lee antes:** §4.2.4 y §4.6.2.

Antes de configurarlo, el anfitrión no llega a los PCs: los paquetes salen por
su ruta por defecto, hacia el router de casa, que no conoce esas redes.

```{.bash .docker}
ping -c2 -W1 10.0.1.10
```

Salida esperada (orientativa; según su router, puede no haber respuesta o llegar
un error *Unreachable*):

```
$ ping -c2 -W1 10.0.1.10
PING 10.0.1.10 (10.0.1.10) 56(84) bytes of data.

--- 10.0.1.10 ping statistics ---
2 packets transmitted, 0 received, 100% packet loss, time 1031ms
```

Se añaden rutas hacia las redes del laboratorio a través de RA (10.200.0.1). La
red del PC Profesor no la necesita, porque está directamente conectada:

```{.bash .docker}
for red in 10.100.0.0/24 10.1.0.0/29 10.2.0.0/29 10.3.0.0/29 10.0.1.0/24 10.0.2.0/24 10.0.3.0/24 10.0.4.0/24; do
  sudo ip route replace $red via 10.200.0.1
done
ip route | grep 10.200.0.1
sudo iptables -t raw -S PREROUTING | grep dk-
```

La última orden comprueba que Docker no ha puesto reglas de la tabla `raw` para
los puentes del laboratorio (§4.5.1). Con `nat-unprotected` (paso 2.2) no debe
mostrar nada. Si muestra reglas del tipo `-d 10.1.0.1/32 ! -i dk-ab -j DROP`,
su Docker es el 28.0 o el 28.1, que las pone pero no admite la opción. En ese
caso, la solución es que las tramas que cruzan los puentes no pasen por
iptables:

```{.bash .docker}
sudo sysctl -w net.bridge.bridge-nf-call-iptables=0
```

Es lo que hace el script, sólo en ese caso, y lo deshace al destruir la red.

Salida esperada:

```
$ ip route | grep 10.200.0.1
10.0.1.0/24 via 10.200.0.1 dev dk-prof
10.0.2.0/24 via 10.200.0.1 dev dk-prof
10.0.3.0/24 via 10.200.0.1 dev dk-prof
10.0.4.0/24 via 10.200.0.1 dev dk-prof
10.1.0.0/29 via 10.200.0.1 dev dk-prof
10.2.0.0/29 via 10.200.0.1 dev dk-prof
10.3.0.0/29 via 10.200.0.1 dev dk-prof
10.100.0.0/24 via 10.200.0.1 dev dk-prof
$ sudo iptables -t raw -S PREROUTING | grep dk-
```

::: captura
**Captura `m2_07_anfitrion.png`:** las rutas del anfitrión hacia el laboratorio.
:::

## 2.10 Pruebas

> **Lee antes:** §4.3.1, §4.3.2 y §4.8.

**Conectividad y caminos.** Un ping a un equipo de cada red y dos `traceroute`:

```{.bash .docker}
for ip in 10.200.0.1 10.100.0.1 10.100.0.11 10.0.1.10 10.0.2.10 10.0.3.10 10.0.4.10; do
  ping -c1 -W1 $ip > /dev/null && echo "$ip OK" || echo "$ip FALLO"
done
traceroute -n 10.0.3.10
docker exec pc1 traceroute -n 10.0.4.10
```

Salida esperada:

```
10.200.0.1 OK
10.100.0.1 OK
10.100.0.11 OK
10.0.1.10 OK
10.0.2.10 OK
10.0.3.10 OK
10.0.4.10 OK
$ traceroute -n 10.0.3.10
traceroute to 10.0.3.10 (10.0.3.10), 30 hops max, 60 byte packets
 1  10.200.0.1  0.031 ms  0.008 ms  0.008 ms
 2  10.1.0.2  0.018 ms  0.012 ms  0.012 ms
 3  10.3.0.2  0.199 ms  0.022 ms  0.016 ms
 4  10.0.3.10  0.052 ms  0.016 ms  0.021 ms
$ docker exec pc1 traceroute -n 10.0.4.10
traceroute to 10.0.4.10 (10.0.4.10), 30 hops max, 46 byte packets
 1  10.0.1.1  0.008 ms  0.003 ms  0.002 ms
 2  10.2.0.1  0.008 ms  0.003 ms  0.001 ms
 3  10.3.0.2  0.004 ms  0.002 ms  0.001 ms
 4  10.0.4.10  0.002 ms  0.002 ms  0.002 ms
```

Cada línea de `traceroute` es un router que ha recibido el paquete con el TTL
agotado y ha respondido; la última es el propio destino. Del anfitrión a PC3:
RA, RB, RD y PC3, el recorrido de §4.3.1.

::: captura
**Captura `m2_08_pruebas.png`:** los pings y los dos `traceroute`.
:::

**Un destino de fuera del laboratorio.** Ningún router tiene salida a Internet,
pero el paquete no debe dar vueltas:

```{.bash .docker}
docker exec pc1 traceroute -n -q1 -w1 -m8 8.8.8.8
```

Salida esperada:

```
traceroute to 8.8.8.8 (8.8.8.8), 8 hops max, 46 byte packets
 1  10.0.1.1  0.004 ms
 2  10.2.0.1  0.001 ms
 3  10.1.0.1  0.001 ms !N
```

RC y RB lo envían por su ruta por defecto hasta RA, que no tiene ninguna ruta
para 8.8.8.8 y responde *Network unreachable* (`!N`). Si RA tuviera una ruta por
defecto hacia RB, el paquete rebotaría entre los dos (§4.3.3), como en el
experimento del paso 2.11.

**El servidor web**, desde el anfitrión y desde un PC:

```{.bash .docker}
curl -s http://10.100.0.11:3000/ | grep -i title
docker exec pc4 wget -qO- http://10.100.0.11:3000/ | grep -i title
```

Las dos órdenes muestran `<title>Data-Logger</title>`. Abra también
`http://10.100.0.11:3000/` en el navegador del anfitrión:

![](3_Practica/2_Parte/documentacion/capturas/docker_web.png){width="70%"}

::: captura
**Captura `m2_09_web.png`:** el servidor web en el navegador.
:::

**El tráfico en un enlace.** Con `tcpdump` se ve qué paquetes cruzan el enlace
RB–RD. En una terminal:

```{.bash .interactivo}
sudo tcpdump -ni dk-bd icmp
```

Y en otra, un ping a PC4 (detrás de RD) y otro a PC1 (detrás de RC):

```{.bash .interactivo}
ping -c2 10.0.4.10
ping -c2 10.0.1.10
```

Salida esperada en la primera terminal:

```
listening on dk-bd, link-type EN10MB (Ethernet), snapshot length 262144 bytes
15:24:09.051725 IP 10.200.0.2 > 10.0.4.10: ICMP echo request, id 28395, seq 1, length 64
15:24:09.051770 IP 10.0.4.10 > 10.200.0.2: ICMP echo reply, id 28395, seq 1, length 64
15:24:10.065171 IP 10.200.0.2 > 10.0.4.10: ICMP echo request, id 28395, seq 2, length 64
15:24:10.065219 IP 10.0.4.10 > 10.200.0.2: ICMP echo reply, id 28395, seq 2, length 64
```

Sólo aparece el ping a PC4: el de PC1 va por la otra rama (`dk-bc`). El origen es
10.200.0.2, el anfitrión: los routers encaminan sin hacer NAT. Pare `tcpdump`
con Ctrl+C.

::: captura
**Captura `m2_10_tcpdump.png`:** las dos terminales, con `tcpdump` y los pings.
:::

**Los registros de fluentd.** fluentd escribe en disco cada 5 segundos:

```{.bash .docker}
sleep 10
find logs -name '*.log' | grep -v buffer | sort
tail -n 2 logs/frr/rb.*.log
```

Salida esperada (líneas recortadas):

```
$ find logs -name '*.log' | grep -v buffer | sort
logs/frr/ra.20261226.log
logs/frr/rb.20261226.log
logs/frr/rc.20261226.log
logs/frr/rd.20261226.log
logs/web/srv.20261226.log
$ tail -n 2 logs/frr/rb.*.log
2026-12-26T15:19:55+00:00  frr.rb  {"container_name":"/rb","source":"stdout","log":"2026/12/26 15:19:54.880 ZEBRA: ...
2026-12-26T15:19:55+00:00  frr.rb  {"container_name":"/rb","source":"stdout","log":"2026/12/26 15:19:54.880 STATIC: ...
```

Cada línea tiene la hora, la etiqueta (`frr.rb`) y un registro JSON con el
mensaje (`log`), el contenedor y el canal (`stdout`), separados por
tabuladores. `logs/web/` guarda de la misma forma las peticiones al servidor.

::: captura
**Captura `m2_11_fluentd_logs.png`:** los ficheros de `logs/` y las últimas líneas del de RB.
:::

## 2.11 Experimento: quitar una ruta y provocar un bucle

> **Lee antes:** §4.3.

En RB se borra la ruta hacia la RED 3:

```{.bash .interactivo}
docker exec -it rb vtysh
```

```{.bash .vtysh}
configure terminal
no ip route 10.0.3.0/24 10.3.0.2
end
show ip route static
exit
```

Ahora, desde el anfitrión:

```{.bash .docker}
ping -c2 -W1 10.0.3.10
traceroute -n -q1 -w1 -m8 10.0.3.10
```

Salida esperada:

```
$ ping -c2 -W1 10.0.3.10
PING 10.0.3.10 (10.0.3.10) 56(84) bytes of data.
From 10.1.0.2 icmp_seq=1 Time to live exceeded
From 10.1.0.2 icmp_seq=2 Time to live exceeded
...
$ traceroute -n -q1 -w1 -m8 10.0.3.10
traceroute to 10.0.3.10 (10.0.3.10), 8 hops max, 60 byte packets
 1  10.200.0.1  0.041 ms
 2  10.1.0.2  0.021 ms
 3  10.200.0.1  0.018 ms
 4  10.1.0.2  0.016 ms
 5  10.200.0.1  0.015 ms
 6  10.1.0.2  0.021 ms
 7  10.200.0.1  0.017 ms
 8  10.1.0.2  0.023 ms
```

Es un **bucle de encaminamiento**. RB ya no conoce 10.0.3.0/24 y usa su ruta por
defecto, hacia RA; la ruta de RA hacia 10.0.3.0/24 apunta a RB. El paquete rebota
entre los dos hasta que el TTL llega a 0 y el router de turno responde *Time to
live exceeded*. El TTL existe precisamente para que un bucle no mantenga un
paquete circulando para siempre.

La ruta se repone con `vtysh -c`, que ejecuta órdenes de FRR sin entrar en la
consola:

```{.bash .docker}
docker exec rb vtysh -c "configure terminal" -c "ip route 10.0.3.0/24 10.3.0.2"
sleep 2
ping -c1 10.0.3.10
```

Los cambios hechos en `vtysh` sólo están en la configuración en marcha. `write
memory` los guardaría en `/etc/frr/frr.conf`, que es nuestro fichero montado; si
no se guardan, `docker restart rb` vuelve a la configuración del fichero.

::: captura
**Captura `m2_12_bucle.png`:** el ping con *Time to live exceeded* y el `traceroute` que rebota entre RA y RB.
:::

## 2.12 Limpieza

```{.bash .docker}
docker rm -f pc1 pc2 pc3 pc4 srv ra rb rc rd fluentd
docker network rm lab3103-prof lab3103-srv lab3103-ab lab3103-bc lab3103-bd \
  lab3103-red1 lab3103-red2 lab3103-red3 lab3103-red4
ip route | grep 10.200.0.1
```

La última orden no muestra nada: las rutas del anfitrión salían por `dk-prof` y
desaparecen con él. La carpeta `logs/` conserva los datos de fluentd; como sus
ficheros son del usuario de fluentd, para borrarla hace falta `sudo rm -rf
~/lab3103-a-mano/logs`. Si tuvo que poner `bridge-nf-call-iptables` a 0 en el
paso 2.9, vuelva a ponerlo a 1 (o reinicie el PC).

## 2.13 Lo mismo con el script

> **Lee antes:** §4.4, §4.5 y §4.6.

`generar` escribe los mismos ficheros que se han escrito a mano. Se comparan:

```{.bash .docker}
cd ~/AGR/3_Practica/2_Parte/codigo
sudo ./despliegue.py generar
diff ~/lab3103-a-mano/routers/rb/frr.conf routers/rb/frr.conf
diff ~/lab3103-a-mano/fluentd/fluent.conf fluentd/fluent.conf
diff ~/lab3103-a-mano/servidor/Dockerfile servidor/Dockerfile
```

```
$ diff ~/lab3103-a-mano/routers/rb/frr.conf routers/rb/frr.conf
0a1
> ! /etc/frr/frr.conf de RB - generado por despliegue.py
```

Sólo cambia el comentario de la primera línea; `fluent.conf` y el `Dockerfile`
son idénticos (`diff` no muestra nada). Lea después el Compose generado:

```{.bash .interactivo}
less docker-compose.yml
```

Cada opción de `docker run` tiene su campo en el Compose:

| A mano | En `docker-compose.yml` |
|---|---|
| `docker network create --subnet ... --gateway ... -o ...` | `networks:` (al final), con `ipam` y `driver_opts` |
| `--name ra --hostname ra` | `container_name: ra` y `hostname: ra` |
| `--network name=lab3103-ab,ip=10.1.0.1` | `networks: ab: ipv4_address: 10.1.0.1` |
| `--cap-add ...` | `cap_add:` |
| `--sysctl ...` | `sysctls:` |
| `-v ...` | `volumes:` |
| `--log-driver fluentd --log-opt ...` | `logging: driver: fluentd` y `options:` |
| `--entrypoint /sbin/tini ... -- /bin/sh /arranque.sh` | `entrypoint:` |
| `--restart unless-stopped` | `restart: unless-stopped` |
| `docker build -t lab3103-servidor servidor/` | `build: ./servidor` e `image: lab3103-servidor` |
| Arrancar fluentd el primero y comprobar que escucha | `healthcheck` de fluentd y `depends_on` con `condition: service_healthy` |
| `ip route replace` en el anfitrión y la comprobación de la tabla `raw` (paso 2.9) | `configurar_anfitrion()` en `despliegue.py` |
| Las pruebas del paso 2.10 | `despliegue.py probar` (41 pruebas) |

Ahora el despliegue completo con el script:

```{.bash .docker}
sudo ./despliegue.py crear
sudo ./despliegue.py probar
sudo ./despliegue.py logs
```

```{.bash .interactivo}
sudo ./despliegue.py consola rb
```

```{.bash .docker}
sudo ./despliegue.py destruir
```

::: captura
**Captura `m2_13_script.png`:** el resultado de `despliegue.py probar` (41/41 pruebas correctas).
:::

# 3. Parte 3: Kubernetes a mano

> **Lee antes:** §5.1 (pods, ReplicaSets, Deployments, etiquetas y bucle de
> reconciliación).

En esta parte, el script ya ejecuta las órdenes de una en una y las muestra con
`$` delante. A mano se hacen las mismas y algunas más, para ver qué pasa por
dentro: `describe`, `-w` (observar los cambios en directo) y algún experimento.

## 3.1 Preparar el clúster

> **Lee antes:** §5.1.2 y §5.3.

```{.bash .k8s}
kubectl version --client
minikube version
```

Si falta alguno, se instala como hace `actividades.sh preparar`:

```{.bash .k8s}
curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install /tmp/kubectl /usr/local/bin/kubectl
curl -fsSLo /tmp/minikube https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install /tmp/minikube /usr/local/bin/minikube
```

Se arranca el clúster. `MINIKUBE_IN_STYLE=false` quita los emoticonos de la
salida de minikube:

```{.bash .k8s}
export MINIKUBE_IN_STYLE=false
minikube start --driver=docker
kubectl get nodes
kubectl get serviceaccount default
kubectl get pods -A
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
```

Salida esperada (orientativa):

```
$ kubectl get nodes
NAME       STATUS   ROLES           AGE   VERSION
minikube   Ready    control-plane   40s   v1.37.0
$ kubectl get serviceaccount default
NAME      AGE
default   35s
$ kubectl get pods -A
NAMESPACE     NAME                               READY   STATUS    RESTARTS   AGE
kube-system   coredns-7d764666f9-x2k8p           1/1     Running   0          35s
kube-system   etcd-minikube                      1/1     Running   0          41s
kube-system   kube-apiserver-minikube            1/1     Running   0          41s
kube-system   kube-controller-manager-minikube   1/1     Running   0          41s
kube-system   kube-proxy-9fz2w                   1/1     Running   0          35s
kube-system   kube-scheduler-minikube            1/1     Running   0          41s
kube-system   storage-provisioner                1/1     Running   0          39s
$ docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
NAMES      IMAGE                                 STATUS
minikube   gcr.io/k8s-minikube/kicbase:v0.0.51   Up About a minute
```

Dos cosas en las que fijarse. Los componentes del plano de control (etcd, la
API, el planificador, el gestor de controladores) se ejecutan también como pods,
en el espacio de nombres `kube-system`. Y el nodo del clúster es un contenedor de
Docker, `minikube`: los pods se ejecutan dentro de él.

::: captura
**Captura `m3_01_cluster.png`:** el nodo `Ready` y los pods de `kube-system`.
:::

**Si falla:** `PROVIDER_DOCKER_NEWGRP` quiere decir que su usuario no está en el
grupo `docker`; `serviceaccount "default" not found`, que el clúster acaba de
arrancar: espere unos segundos y repita (§5.3).

## 3.2 Actividad 1: pod y port forwarding

> **Lee antes:** §5.4.

```{.bash .k8s}
kubectl run nginx-pod --image=nginx:alpine --port=80
kubectl get pods
kubectl wait --for=condition=Ready pod/nginx-pod --timeout=180s
kubectl get pod nginx-pod -o wide
kubectl describe pod nginx-pod
```

Si repite `kubectl get pods` justo después de crearlo, verá el pod en
`ContainerCreating` mientras se descarga la imagen, y después en `Running`. En
`describe`, fíjese en la etiqueta `run=nginx-pod`, la IP, el contenedor con su
puerto `80/TCP` y, al final, los eventos, que cuentan la vida del pod. Salida
esperada (orientativa):

```
$ kubectl get pod nginx-pod -o wide
NAME        READY   STATUS    RESTARTS   AGE   IP            NODE       NOMINATED NODE   READINESS GATES
nginx-pod   1/1     Running   0          10s   10.244.0.18   minikube   <none>           <none>
$ kubectl describe pod nginx-pod
...
Events:
  Type    Reason     Age   From               Message
  ----    ------     ----  ----               -------
  Normal  Scheduled  12s   default-scheduler  Successfully assigned default/nginx-pod to minikube
  Normal  Pulling    11s   kubelet            Pulling image "nginx:alpine"
  Normal  Pulled     5s    kubelet            Successfully pulled image "nginx:alpine" in 6.2s ...
  Normal  Created    5s    kubelet            Created container: nginx-pod
  Normal  Started    5s    kubelet            Started container nginx-pod
```

La IP del pod es de la red interna del clúster y no se alcanza desde el
anfitrión. Compruébelo:

```{.bash .k8s}
curl --max-time 3 http://$(kubectl get pod nginx-pod -o jsonpath='{.status.podIP}')/
```

`curl` termina por tiempo (`curl: (28) Connection timed out`). Para llegar al pod
hace falta el *port forwarding*. En **otra terminal**:

```{.bash .interactivo}
kubectl port-forward pod/nginx-pod 8080:80
```

```
Forwarding from 127.0.0.1:8080 -> 80
Forwarding from [::1]:8080 -> 80
```

Se queda en primer plano mientras dura el túnel. En la primera terminal:

```{.bash .k8s}
curl -s http://localhost:8080 | grep -i title
kubectl logs nginx-pod | tail -2
```

```
$ curl -s http://localhost:8080 | grep -i title
<title>Welcome to nginx!</title>
```

`kubectl logs` muestra las peticiones en el registro de acceso de nginx, con
origen 127.0.0.1 porque llegan por el túnel; en la segunda terminal aparece
`Handling connection for 8080` por cada conexión. Abra también
`http://localhost:8080` en el navegador:

![](3_Practica/3_Parte/documentacion/capturas/k8s_1_navegador.png){width="60%"}

Pare el túnel con Ctrl+C en la segunda terminal.

::: captura
**Capturas:** `m3_02_pod.png` (`get pod -o wide` y los eventos de `describe`), `m3_03_port_forward.png` (las dos terminales, con el túnel y el `curl`) y `m3_04_navegador.png` (la página de nginx en el navegador).
:::

## 3.3 Actividad 2: pod con etiqueta y ReplicaSet

> **Lee antes:** §5.5.

Los manifiestos están en `3_Practica/3_Parte/codigo/manifiestos/`. Escríbalos una vez a
mano si quiere fijarse en su estructura, o al menos léalos con `cat` antes de
aplicarlos:

```{.bash .k8s}
cd ~/AGR/3_Practica/3_Parte/codigo/manifiestos
cat 2-pod-server.yaml
kubectl apply -f 2-pod-server.yaml
kubectl get pods --show-labels
cat 2-rs-server.yaml
kubectl apply -f 2-rs-server.yaml
kubectl get rs rs-server
kubectl get pods --show-labels
```

Salida esperada:

```
$ kubectl get rs rs-server
NAME        DESIRED   CURRENT   READY   AGE
rs-server   1         1         1       3s
$ kubectl get pods --show-labels
NAME            READY   STATUS    RESTARTS   AGE   LABELS
manual-server   1/1     Running   0          4s    app=server
nginx-pod       1/1     Running   0          67s   run=nginx-pod
```

El ReplicaSet tiene su réplica y no ha creado ningún pod `rs-server-xxxxx`: ha
**adoptado** `manual-server`, que cumple su selector `app=server`. ¿Cómo se
comprueba qué pod gestiona?

```{.bash .k8s}
kubectl get pod manual-server -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}'
kubectl describe pod manual-server | grep "Controlled By"
kubectl describe rs rs-server
```

```
$ kubectl get pod manual-server -o jsonpath='{.metadata.ownerReferences[0].kind}/...'
ReplicaSet/rs-server
$ kubectl describe pod manual-server | grep "Controlled By"
Controlled By:  ReplicaSet/rs-server
```

En `describe rs` no hay ningún evento `SuccessfulCreate`: no ha creado pods.

**Experimento: escalar.** Se piden 3 réplicas y se vuelve a 1:

```{.bash .k8s}
kubectl scale rs rs-server --replicas=3
kubectl get pods -l app=server
kubectl scale rs rs-server --replicas=1
kubectl get pods -l app=server
```

Con 3 réplicas, el ReplicaSet crea dos pods `rs-server-xxxxx` a partir de su
plantilla. Al volver a 1 borra dos, y prefiere los más recientes, así que queda
`manual-server`. Compruebe que es así, porque la actividad 3 parte de ese
estado. Si no lo fuera, empiece de nuevo la actividad: `kubectl delete rs
rs-server`, `kubectl delete pod manual-server --ignore-not-found` y los dos
`kubectl apply`.

::: captura
**Capturas:** `m3_05_replicaset.png` (`get rs` y `get pods --show-labels`) y `m3_06_propietario.png` (`ownerReferences` y `Controlled By`).
:::

## 3.4 Actividad 3: ReplicaSet con dos contenedores por pod

> **Lee antes:** §5.6.

```{.bash .k8s}
diff 2-rs-server.yaml 3-rs-server.yaml
kubectl apply -f 3-rs-server.yaml
sleep 5
kubectl wait --for=condition=Ready pod -l app=server --timeout=180s
kubectl get pods -l app=server
kubectl get pods -l app=server -o custom-columns='POD:.metadata.name,CONTENEDORES:.spec.containers[*].name,CREADO_POR:.metadata.ownerReferences[0].name'
```

Salida esperada:

```
$ kubectl get pods -l app=server
NAME              READY   STATUS    RESTARTS   AGE
manual-server     1/1     Running   0          2m32s
rs-server-qfqzf   2/2     Running   0          5s
$ kubectl get pods -l app=server -o custom-columns='...'
POD               CONTENEDORES        CREADO_POR
manual-server     nginx               rs-server
rs-server-qfqzf   nginx,comprobador   rs-server
```

Hay 2 réplicas, pero no son iguales: el ReplicaSet sólo cuenta pods, no comprueba
que coincidan con la plantilla (§5.6.3). La solución manual es borrar el pod
antiguo para que lo vuelva a crear con la plantilla nueva:

```{.bash .k8s}
kubectl delete pod manual-server
sleep 5
kubectl wait --for=condition=Ready pod -l app=server --timeout=180s
kubectl get pods -l app=server -o custom-columns='POD:.metadata.name,CONTENEDORES:.spec.containers[*].name,CREADO_POR:.metadata.ownerReferences[0].name'
POD=$(kubectl get pods -l app=server -o jsonpath='{.items[0].metadata.name}')
kubectl logs $POD -c comprobador --tail=3
kubectl exec $POD -c comprobador -- wget -qO- http://localhost:80 | grep -i title
```

`kubectl wait` espera a que los pods con esa etiqueta estén listos. Salida
esperada (orientativa):

```
POD               CONTENEDORES        CREADO_POR
rs-server-98q86   nginx,comprobador   rs-server
rs-server-qfqzf   nginx,comprobador   rs-server
$ kubectl logs $POD -c comprobador --tail=3
nginx OK
nginx OK
nginx OK
$ kubectl exec $POD -c comprobador -- wget -qO- http://localhost:80 | grep -i title
<title>Welcome to nginx!</title>
```

Con más de un contenedor por pod, `logs` y `exec` necesitan `-c` para saber a
cuál se refieren. La última orden se ejecuta en el contenedor `comprobador`
(busybox) y obtiene la página de nginx en `localhost`: los contenedores de un pod
comparten la red.

::: captura
**Capturas:** `m3_07_rs_plantilla.png` (los dos pods distintos tras aplicar `3-rs-server.yaml`) y `m3_08_rs_solucion.png` (los dos pods iguales y el registro del `comprobador`).
:::

## 3.5 Actividad 4: Deployment y actualización

> **Lee antes:** §5.7.

Abra una **segunda terminal** para ver los pods cambiar en directo durante toda
la actividad (se sale con Ctrl+C):

```{.bash .interactivo}
kubectl get pods -l app=web -w
```

En la primera terminal, la versión 1:

```{.bash .k8s}
cat 4-deployment-v1.yaml
kubectl apply -f 4-deployment-v1.yaml
kubectl rollout status deployment/web
kubectl get deployment web
kubectl get rs,pods -l app=web
```

Salida esperada (orientativa):

```
$ kubectl get deployment web
NAME   READY   UP-TO-DATE   AVAILABLE   AGE
web    3/3     3            3           20s
$ kubectl get rs,pods -l app=web
NAME                            DESIRED   CURRENT   READY   AGE
replicaset.apps/web-9bd756c7f   3         3         3       20s

NAME                      READY   STATUS    RESTARTS   AGE
pod/web-9bd756c7f-7xnrh   1/1     Running   0          20s
pod/web-9bd756c7f-k7f9w   1/1     Running   0          20s
pod/web-9bd756c7f-phvmm   1/1     Running   0          20s
```

Los nombres muestran la cadena de propietarios: el Deployment `web` crea el
ReplicaSet `web-9bd756c7f` (el sufijo resume la plantilla), y este crea los pods
`web-9bd756c7f-xxxxx`. Ahora, la actualización a `python:3.6-alpine`:

```{.bash .k8s}
diff 4-deployment-v1.yaml 4-deployment-v2.yaml
kubectl apply -f 4-deployment-v2.yaml
kubectl rollout status deployment/web
```

Además de la imagen y la anotación, la versión 2 indica la orden del
contenedor: `python -u -m http.server 80`. Sin ella, el contenedor de Python
terminaría nada más arrancar y la actualización se quedaría detenida (§5.7.3 y
§5.7.5).

Observe la segunda terminal mientras `rollout status` espera: aparece un pod
nuevo, pasa a `Running` y, unos 10 segundos después (`minReadySeconds`), uno de
nginx pasa a `Terminating`. Así, de uno en uno, hasta tener tres pods de Python.
Salida esperada de `rollout status` (orientativa):

```
$ kubectl rollout status deployment/web
Waiting for deployment "web" rollout to finish: 1 out of 3 new replicas have been updated...
Waiting for deployment "web" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "web" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "web" rollout to finish: 1 old replicas are pending termination...
deployment "web" successfully rolled out
```

Después:

```{.bash .k8s}
kubectl get rs -l app=web
kubectl get pods -l app=web
kubectl describe deployment web
kubectl logs deployment/web
```

Salida esperada (orientativa; los sufijos de los nombres serán otros, y la de
`describe` está abreviada):

```
$ kubectl get rs -l app=web
NAME             DESIRED   CURRENT   READY   AGE
web-6b7c9d5f48   3         3         3       45s
web-9bd756c7f    0         0         0       2m
$ kubectl get pods -l app=web
NAME                   READY   STATUS    RESTARTS   AGE
web-6b7c9d5f48-2kqzt   1/1     Running   0          45s
web-6b7c9d5f48-8w5mn   1/1     Running   0          31s
web-6b7c9d5f48-tx7rd   1/1     Running   0          17s
$ kubectl describe deployment web
...
MinReadySeconds:        10
RollingUpdateStrategy:  25% max unavailable, 25% max surge
...
Events:
  Type    Reason             Age   From                   Message
  ----    ------             ----  ----                   -------
  Normal  ScalingReplicaSet  2m    deployment-controller  Scaled up replica set web-9bd756c7f from 0 to 3
  Normal  ScalingReplicaSet  45s   deployment-controller  Scaled up replica set web-6b7c9d5f48 from 0 to 1
  Normal  ScalingReplicaSet  33s   deployment-controller  Scaled down replica set web-9bd756c7f from 3 to 2
  Normal  ScalingReplicaSet  31s   deployment-controller  Scaled up replica set web-6b7c9d5f48 from 1 to 2
  Normal  ScalingReplicaSet  19s   deployment-controller  Scaled down replica set web-9bd756c7f from 2 to 1
  Normal  ScalingReplicaSet  17s   deployment-controller  Scaled up replica set web-6b7c9d5f48 from 2 to 3
  Normal  ScalingReplicaSet  5s    deployment-controller  Scaled down replica set web-9bd756c7f from 1 to 0
$ kubectl logs deployment/web
Found 3 pods, using pod/web-6b7c9d5f48-2kqzt
Serving HTTP on 0.0.0.0 port 80 (http://0.0.0.0:80/) ...
```

Los eventos son el registro de la actualización (§5.7.2): el ReplicaSet nuevo
sube de 1 en 1 y el antiguo baja de 1 en 1, siempre con al menos 3 pods
disponibles. El antiguo se queda con 0 pods, pero no se borra: es la revisión 1
del historial. `logs` muestra el arranque del servidor de Python en uno de los
pods nuevos. Para comprobar que responde, desde uno de ellos (copie el nombre
de la salida de `get pods`):

```{.bash .manual}
kubectl exec web-6b7c9d5f48-2kqzt -- wget -qO- http://127.0.0.1/ | head -n 6
```

Devuelve un listado de directorio (`<title>Directory listing for /</title>`):
`http.server` sirve los ficheros de la carpeta de trabajo.

::: captura
**Capturas:** `m3_09_deployment.png` (la versión 1 con sus tres pods) y `m3_10_actualizacion.png` (`rollout status`, los ReplicaSets, los eventos del Deployment y el registro del pod).
:::

## 3.6 Actividad 5: historial y vuelta a la versión 1

> **Lee antes:** §5.8.

Con la segunda terminal todavía observando los pods:

```{.bash .k8s}
diff 4-deployment-v2.yaml 5-deployment-v3.yaml
kubectl apply -f 5-deployment-v3.yaml
kubectl rollout status deployment/web
kubectl get pods -l app=web
kubectl rollout history deployment/web
kubectl rollout history deployment/web --revision=2
```

La actualización es como la anterior: los tres pods de Python 3.6 se sustituyen,
de uno en uno, por tres de Python 3.7. Salida esperada del historial:

```
$ kubectl rollout history deployment/web
deployment.apps/web
REVISION  CHANGE-CAUSE
1         Versión 1: imagen nginx:alpine
2         Versión 2: imagen python:3.6-alpine
3         Versión 3: imagen python:3.7-alpine
```

`--revision=2` muestra la plantilla completa de esa revisión: la imagen
`python:3.6-alpine`, su orden y la anotación `change-cause`. Ahora, la vuelta a
la primera versión sin tocar ningún manifiesto:

```{.bash .k8s}
kubectl rollout undo deployment/web --to-revision=1
kubectl rollout status deployment/web
kubectl get rs,pods -l app=web
kubectl get deployment web -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl rollout history deployment/web
```

Salida esperada (orientativa):

```
$ kubectl rollout undo deployment/web --to-revision=1
Warning: resource deployments/web was previously managed with 'kubectl apply'. ...
deployment.apps/web rolled back
$ kubectl rollout status deployment/web
Waiting for deployment "web" rollout to finish: 1 out of 3 new replicas have been updated...
...
deployment "web" successfully rolled out
$ kubectl get rs,pods -l app=web
NAME                             DESIRED   CURRENT   READY   AGE
replicaset.apps/web-6b7c9d5f48   0         0         0       3m
replicaset.apps/web-7f4d8b6c59   0         0         0       1m30s
replicaset.apps/web-9bd756c7f    3         3         3       4m

NAME                      READY   STATUS    RESTARTS   AGE
pod/web-9bd756c7f-4hzkp   1/1     Running   0          40s
pod/web-9bd756c7f-m2c8v   1/1     Running   0          26s
pod/web-9bd756c7f-xq9fd   1/1     Running   0          12s
$ kubectl get deployment web -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
nginx:alpine
$ kubectl rollout history deployment/web
deployment.apps/web
REVISION  CHANGE-CAUSE
2         Versión 2: imagen python:3.6-alpine
3         Versión 3: imagen python:3.7-alpine
4         Versión 1: imagen nginx:alpine
```

El Deployment ha reutilizado el ReplicaSet de la revisión 1 (`web-9bd756c7f`, el
mismo sufijo que al principio), que ahora es la revisión 4, y lo ha vuelto a
escalar de 0 a 3. Los pods de nginx son nuevos, porque ese ReplicaSet no tenía
ninguno desde la actividad 4. El aviso de kubectl se explica en §5.8.2.

::: captura
**Capturas:** `m3_11_historial.png` (los pods con python 3.7 y el historial con las tres versiones) y `m3_12_rollback.png` (la vuelta atrás, la imagen y el historial final).
:::

## 3.7 Limpieza y comparación con el script

> **Lee antes:** §5.2 y §5.9.

Pare la observación de la segunda terminal (Ctrl+C) y borre los objetos:

```{.bash .k8s}
kubectl delete deployment web
kubectl delete rs rs-server
kubectl delete pod nginx-pod
kubectl get all
```

`get all` sólo debe mostrar `service/kubernetes`, el servicio de la propia API.
Ahora lo mismo con el script, que se detiene tras cada paso:

```{.bash .k8s}
cd ~/AGR/3_Practica/3_Parte/codigo
PAUSA=1 ./actividades.sh todas
./actividades.sh limpiar
```

| Función del script | Paso de esta guía |
|---|---|
| `preparar` y `comprobar_cluster` | 3.1 |
| `actividad1` ... `actividad5` | 3.2 a 3.6 |
| `limpiar` | 3.7 |

Al terminar, `minikube stop` para el clúster y lo conserva para otro día;
`minikube delete` lo borra por completo.

# 4. Lista de capturas

Van en `3_Practica/<n>_Parte/documentacion/capturas/manual/`, según la parte:
`m1_` en la parte 1, `m2_` en la 2 y `m3_` en la 3.

| Fichero | Qué muestra | Paso |
|---|---|---|
| `m1_01_lxcbr0.png` | `lxc-net` activo y el puente `lxcbr0` | 1.1 |
| `m1_02_docker_user.png` | Reglas de `DOCKER-USER` para `lxcbr0` | 1.2 |
| `m1_03_lxc_create.png` | Final de `lxc-create` y `lxc-ls -f` con `web1` en marcha | 1.3 |
| `m1_04_dentro.png` | Sistema, red y procesos dentro del contenedor | 1.4 |
| `m1_05_node.png` | Node.js 22, el error de `node bin/www` y `node app.js` | 1.5 |
| `m1_06_servicio.png` | `systemctl status ssr-server` y `ss -ltnp` | 1.6 |
| `m1_07_navegador.png` | El servidor en el navegador | 1.7 |
| `m1_08_balanceador.png` | Tres contenedores y el reparto de peticiones | 1.8 |
| `m1_09_script.png` | `desplegar_lxc.sh probar` | 1.9 |
| `m2_01_redes.png` | Las 9 redes y los puentes (sólo `dk-prof` con dirección) | 2.2 |
| `m2_02_fluentd.png` | fluentd escuchando en el puerto 24224 | 2.3 |
| `m2_03_routers.png` | `docker ps` y el arranque de RB | 2.5 |
| `m2_04_vtysh.png` | `show ip route` en RB | 2.6 |
| `m2_05_servidor.png` | Imagen del servidor y el servidor en marcha | 2.7 |
| `m2_06_pcs.png` | Rutas de PC1 y `traceroute` a PC2 | 2.8 |
| `m2_07_anfitrion.png` | Rutas del anfitrión vía RA | 2.9 |
| `m2_08_pruebas.png` | Pings y `traceroute` | 2.10 |
| `m2_09_web.png` | El servidor web en el navegador | 2.10 |
| `m2_10_tcpdump.png` | Tráfico en el enlace RB–RD | 2.10 |
| `m2_11_fluentd_logs.png` | Ficheros de fluentd y registros de RB | 2.10 |
| `m2_12_bucle.png` | Bucle de encaminamiento entre RA y RB | 2.11 |
| `m2_13_script.png` | `despliegue.py probar`: 41/41 | 2.13 |
| `m3_01_cluster.png` | Nodo y pods de `kube-system` | 3.1 |
| `m3_02_pod.png` | `nginx-pod` y sus eventos | 3.2 |
| `m3_03_port_forward.png` | El túnel y el `curl` | 3.2 |
| `m3_04_navegador.png` | nginx en el navegador | 3.2 |
| `m3_05_replicaset.png` | El ReplicaSet que adopta `manual-server` | 3.3 |
| `m3_06_propietario.png` | `ownerReferences` y `Controlled By` | 3.3 |
| `m3_07_rs_plantilla.png` | Dos réplicas distintas | 3.4 |
| `m3_08_rs_solucion.png` | Dos réplicas iguales y el `comprobador` | 3.4 |
| `m3_09_deployment.png` | Deployment versión 1 | 3.5 |
| `m3_10_actualizacion.png` | Actualización completada, eventos y registro del pod | 3.5 |
| `m3_11_historial.png` | Historial con las tres versiones | 3.6 |
| `m3_12_rollback.png` | Vuelta a la versión 1 | 3.6 |

# 5. Problemas frecuentes

| Síntoma | Causa | Solución |
|---|---|---|
| `zsh: command not found: $` | Se ha copiado el prompt de una salida esperada | Copie sólo las órdenes de los recuadros azules |
| `zsh: no matches found: ...` | Un argumento con `[ ]`, `*` o `?` sin comillas | Mantenga las comillas de la guía |
| `ip route \| grep 10.0.3.0` no muestra nada; el anfitrión no llega a los contenedores LXC | NetworkManager ha adoptado `lxcbr0` | Paso 1.2: marcar `lxcbr0` y `veth*` como no gestionadas y reponer la ruta |
| `permission denied while trying to connect to the Docker daemon socket` | Su usuario no está en el grupo `docker` | `sudo usermod -aG docker $USER` y volver a iniciar la sesión |
| `Pool overlaps with other one on this address space` | Ya existe una red de Docker con esas direcciones | `docker network ls` y `docker network rm` |
| `Conflict. The container name ... is already in use` | Queda un contenedor de una prueba anterior | `docker rm -f` con su nombre |
| El anfitrión no llega a los PCs | Faltan las rutas del paso 2.9, o la red de la práctica 2 sigue desplegada | `ip route` e `ip -br addr`: 10.200.0.2 sólo debe estar en `dk-prof` |
| Los contenedores LXC no salen a Internet | El cortafuegos de Docker descarta su tráfico | Reglas de `DOCKER-USER` del paso 1.2 (con la unidad de systemd, para que vuelvan al reiniciar) |
| `lxc-attach`: `Failed to get init pid` | El contenedor está parado, por ejemplo tras reiniciar el PC | `sudo lxc-start -n web1`; con `lxc.start.auto = 1` (paso 1.3) arranca solo |
| Desde un router, los pings a las direcciones de otro router en otras redes fallan | Docker 28 descarta los paquetes que no llegan por la red del contenedor | `gateway_mode_ipv4=nat-unprotected` en todas las redes (paso 2.2) |
| `despliegue.py` dice que LXC usa 10.0.3.0/24 | La red de LXC de la parte 1 está en marcha | `sudo systemctl stop lxc-net` |
| `node bin/www` o `npm start` terminan con `EADDRINUSE` | `app.js` ya abre el puerto 3000 | Lanzar `node app.js` |
| `docker logs` de un router vacío o fluentd sin ficheros | fluentd escribe cada 5 segundos | Espere y repita |
| minikube: `PROVIDER_DOCKER_NEWGRP` | Su usuario no puede usar Docker | Grupo `docker`, como arriba |
| `serviceaccount "default" not found` | El clúster acaba de arrancar | Espere unos segundos y repita |
