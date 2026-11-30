---
titulo: "Administración y Gestión de Redes"
subtitulo: "Contenedores: LXC, red definida por software con Docker y Kubernetes"
subtitulo2: "Práctica 3"
participantes:
  - "Pablo, Elvira Calatayud"
---

# Configuración previa necesaria

Para el desarrollo de esta práctica hemos usado nuestro propio equipo: un AMD
Ryzen 7 7700X con 30 GiB de RAM y Ubuntu 26.04. Necesitamos los siguientes
requisitos instalados:

- Docker Engine con el plugin Compose, desde el repositorio oficial de Docker [3]. Para que minikube pueda usar Docker sin `sudo`, nuestro usuario tiene que pertenecer al grupo `docker`.
- Python 3 con la librería PyYAML, que usa el script de la red con Docker para generar el fichero Docker Compose.
- LXC, que instala el propio script de la primera parte si no está.
- kubectl y minikube [9], que instala el script de la tercera parte.

Comprobamos la instalación de Docker y damos permisos a nuestro usuario con los
siguientes comandos:

```
docker compose version
python3 -c "import yaml"
sudo usermod -aG docker $USER && newgrp docker
docker ps
```

Todo el código de la práctica está en el repositorio
<https://github.com/PabloElviraCalatayud/AGR>, en la carpeta `practica3`: un
script por cada parte y los ficheros de configuración que generan.

# Contenerización de aplicaciones usando LXC

En esta parte de la práctica nos centramos en LXC (Linux Containers) [1]. A
diferencia de Docker, LXC se comporta como una «máquina virtual ligera»: cada
contenedor tiene su propio sistema completo, con systemd y sus servicios, pero
comparte el kernel del anfitrión, sin la sobrecarga de un hipervisor. Hemos
elegido Ubuntu 22.04 (Jammy) por su estabilidad y su compatibilidad con
Node.js.

Se nos pide un script que despliegue un contenedor con el servidor web Node.js
SSR-master-server [2], accesible desde el anfitrión. Como funcionalidad
adicional, el script puede desplegar varias instancias de la misma web en
contenedores distintos, con un balanceador delante:

```{.bash include="practica3/parte1-lxc/desplegar_lxc.sh"}
```

El script automatiza la creación y el despliegue de los contenedores:

- Preparación del anfitrión: instala LXC si no está y arranca su red (`lxcbr0`, 10.0.3.0/24). Como Docker deja el reenvío del cortafuegos en DROP, añade reglas en la cadena `DOCKER-USER` para que los contenedores LXC tengan salida a Internet. También comprueba que no esté desplegada la RED 3 del laboratorio, que usa la misma subred.
- Creación: cada contenedor se crea con `lxc-create -t download` a partir de la imagen de Ubuntu 22.04 y se arranca con `lxc-start`. El script espera a que tenga dirección IP y resolución de nombres.
- Instalación del servidor: con `lxc-attach` se ejecutan los comandos dentro del contenedor. Instala Node.js 22 desde NodeSource, clona el servidor de GitHub (o lo actualiza si ya existe), instala sus dependencias con `npm install` y lo deja como servicio systemd (`ssr-server`) con un usuario sin privilegios. El servidor se lanza con `node app.js`, porque `npm start` falla con `EADDRINUSE`.
- Varias instancias: con `crear -n N` se crean los contenedores `web1` a `webN` y un contenedor `lb` con nginx, que reparte las peticiones entre ellos. nginx añade la cabecera `X-Instancia` con la instancia que ha atendido cada petición.
- Pruebas: la orden `probar` comprueba en cada instancia que el servicio está activo, que responde dentro del contenedor y desde el anfitrión, y que guarda datos (`/record`). También muestra el reparto de peticiones del balanceador.

Hemos desplegado tres instancias con el balanceador con el siguiente comando:

```
sudo ./desplegar_lxc.sh crear -n 3
```

Al terminar, el script muestra los contenedores en marcha y la dirección de
cada uno. Cada instancia recibe una dirección de la red de LXC, y el
balanceador escucha en el puerto 80:

![](practica3/doc/development/capturas/lxc_estado.png){width="60%"}

Desde el navegador del anfitrión accedemos al servidor web de la primera
instancia, en `http://10.0.3.126:3000/`:

![](practica3/doc/development/capturas/lxc_web.png){width="80%"}

# Despliegue de una red definida por software usando Docker

Se nos ha pedido desarrollar un script que despliegue con Docker la red del
laboratorio 3103:

![](practica3/doc/entregables/src/img/red_enunciado.png){width="50%"}

El script debe generar el fichero Docker Compose, instalar la Software Routing
Suite en los routers con las rutas estáticas necesarias para la conectividad
global, desplegar un servicio web en el servidor y activar fluentd para
recoger los registros de los servicios Free Range Routing.

## Plan de numeración

Hemos seguido el plano del laboratorio 3103, el mismo que en la práctica 2.
La red tiene 4 routers (RA, RB, RC y RD), el servidor web SRV (10.100.0.11) y
un PC en cada red inferior (10.0.N.10). El anfitrión hace de PC del profesor
(10.200.0.2). En cada red el router tiene la dirección .1.

Cada red es una red bridge de Docker [4], con un puente `dk-<red>` en el
anfitrión. Docker reserva una dirección de cada red para ese puente: por eso
los enlaces entre routers son /29 en lugar de /30, con las mismas direcciones
.1 y .2 del plano. En la red del profesor, la dirección del puente es
precisamente la del anfitrión (10.200.0.2). En las demás se le quita la
dirección, para que el anfitrión llegue al laboratorio a través de RA, como un
equipo más:

![](practica3/doc/entregables/src/img/topologia_docker.png)

## Tablas de enrutamiento

Como en la práctica 2, los routers de los extremos sólo necesitan una ruta por
defecto hacia RB, que es el único que conoce las redes de cada rama. Bastan 8
rutas estáticas, configuradas con FRR [5]:

| Router | Destino | Siguiente salto |
|---|---|---|
| RA | 0.0.0.0/0 | 10.1.0.2 (RB) |
| RB | 10.0.1.0/24 y 10.0.2.0/24 | 10.2.0.2 (RC) |
| RB | 10.0.3.0/24 y 10.0.4.0/24 | 10.3.0.2 (RD) |
| RB | 0.0.0.0/0 | 10.1.0.1 (RA) |
| RC | 0.0.0.0/0 | 10.2.0.1 (RB) |
| RD | 0.0.0.0/0 | 10.3.0.1 (RB) |

El script escribe estas rutas, con el comando `ip route <destino> <siguiente
salto>`, en el fichero `routers/<router>/frr.conf` de cada router, que también
activa el registro de FRR en `/var/log/frr/frr.log`.

## Script de despliegue

Nuestro script de Python es el siguiente:

```{.python include="practica3/parte2-docker/despliegue.py"}
```

Sus bloques funcionales son:

- Plan de numeración: los diccionarios `REDES` y `CONTENEDORES` definen las redes, con su subred y la dirección del anfitrión, y cada contenedor, con su papel, sus direcciones y sus rutas o su puerta de enlace.
- Generación de ficheros: la orden `generar` escribe con PyYAML el `docker-compose.yml`, el `frr.conf` de cada router, el script de arranque de los routers, el `Dockerfile` del servidor y la configuración de fluentd.
- Routers: usan la imagen oficial de FRR 8.4 [6]. Su script de arranque quita la ruta por defecto que pone Docker, arranca FRR (zebra y staticd), aplica `frr.conf` con `vtysh -b` y vuelca el registro de FRR a la salida estándar.
- Servidor: su imagen se construye desde `node:22-alpine`, clona SSR-master-server e instala sus dependencias. Al arrancar pone la ruta por defecto hacia RA.
- PCs: usan la imagen `alpine`, cuyo busybox ya incluye `ip`, `ping`, `traceroute` y `wget`, y sólo cambian su ruta por defecto.
- Anfitrión: el script le da rutas hacia el laboratorio a través de RA y comprueba que su dirección no esté ya en uso, por ejemplo por la red de la práctica 2.
- Gestión: órdenes para crear, probar, consultar el estado y los registros, abrir una consola (`vtysh` en los routers) y destruir la red.

El script genera el fichero `docker-compose.yml` con un servicio por
contenedor. Cada router tiene sus tres redes con su dirección fija
(`ipv4_address`), la imagen de FRR, los permisos de red que necesita
(`NET_ADMIN`), el reenvío IP activado (`sysctls`) y su `frr.conf` montado como
volumen. Cada red es de tipo `bridge`, con su subred, el nombre de su puente y
la dirección reservada para el anfitrión.

## Recogida de datos con fluentd

Para recoger los datos de los servicios Free Range Routing hemos añadido al
Docker Compose el contenedor `fluentd` [8], que escucha en el puerto 24224 del
anfitrión. Los routers, y también el servidor web, usan el *logging driver*
`fluentd` de Docker [7]: Docker envía todo lo que el contenedor escribe en su
salida estándar a fluentd, con la etiqueta `frr.<router>` o `web.<contenedor>`.
Los routers no arrancan hasta que fluentd acepta conexiones (`healthcheck` y
`depends_on`), para no perder sus primeros registros. fluentd guarda los datos
en la carpeta `logs/` del anfitrión, un fichero por router y por día
(`logs/frr/<router>.<fecha>.log`), según su configuración
(`fluentd/fluent.conf`): una fuente `forward` en el puerto 24224 y una salida
`file` para cada etiqueta.

## Despliegue y plan de pruebas

Para desplegar la red y lanzar el plan de pruebas introducimos los siguientes
comandos:

```
cd practica3/parte2-docker
sudo ./despliegue.py crear
sudo ./despliegue.py probar --informe /tmp/pruebas_docker.txt
sudo ./despliegue.py logs
```

El plan de pruebas comprueba la conectividad global en cinco bloques: el ping
del anfitrión a todas las direcciones de los contenedores y su acceso al
servidor web, el `traceroute` a cada PC, el ping a las 18 direcciones de la red
y el acceso web desde cada contenedor, las tablas de FRR de los routers y los
datos guardados por fluentd. El resultado son 40 pruebas correctas de 40:

![](practica3/doc/development/capturas/docker_crear_probar.png){width="58%"}

Los contenedores en marcha, con fluentd en estado `healthy`:

![](practica3/doc/development/capturas/docker_ps.png)

El `traceroute` desde el anfitrión hasta PC4 pasa por RA, RB y RD, el camino
de las tablas de enrutamiento, y la tabla de RB tiene sus 5 rutas estáticas
instaladas (`S>*`):

```{titulo="/tmp/pruebas_docker.txt (extracto)"}
[OK] anfitrion traceroute 10.0.4.10
       1  10.200.0.1  0.013 ms
       2  10.1.0.2  0.013 ms
       3  10.3.0.2  0.020 ms
       4  10.0.4.10  0.025 ms
[OK] rb        show ip route
      S>* 0.0.0.0/0 [1/0] via 10.1.0.1, eth2, weight 1, 00:00:18
      S>* 10.0.1.0/24 [1/0] via 10.2.0.2, eth0, weight 1, 00:00:18
      S>* 10.0.2.0/24 [1/0] via 10.2.0.2, eth0, weight 1, 00:00:18
      S>* 10.0.3.0/24 [1/0] via 10.3.0.2, eth1, weight 1, 00:00:18
      S>* 10.0.4.0/24 [1/0] via 10.3.0.2, eth1, weight 1, 00:00:18
      C>* 10.1.0.0/29 is directly connected, eth2, 00:00:18
      C>* 10.2.0.0/29 is directly connected, eth0, 00:00:18
      C>* 10.3.0.0/29 is directly connected, eth1, 00:00:18
```

Comprobamos que fluentd ha guardado los datos de FRR en la ruta indicada. Este
es el registro de RA, con el arranque de watchfrr, zebra y staticd y la lectura
de su configuración:

```{include="practica3/doc/development/salidas/logs_fluentd_ra.txt"}
```

Por último, el anfitrión accede al servidor web en `http://10.100.0.11:3000/`,
atravesando RA:

![](practica3/doc/development/capturas/docker_web.png){width="80%"}

## Configuraciones adicionales

Además de lo pedido, el anfitrión es un equipo más de la red (el PC
Profesor), sin dirección en las redes del laboratorio; fluentd recoge también
los registros del servidor web; los routers esperan a que fluentd esté listo;
todos los contenedores se reinician solos si fallan (`restart: unless-stopped`)
y el script comprueba automáticamente la conectividad, las rutas y los datos de
fluentd.

# Monitorización y gestión de SDN usando Kubernetes

Para esta parte hemos usado minikube, que crea un clúster de Kubernetes local
dentro de un contenedor de Docker. El script `actividades.sh` instala kubectl
y minikube y ejecuta paso a paso cada actividad, mostrando cada comando antes
de ejecutarlo. Los manifiestos YAML están en la carpeta `manifiestos`:

```
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install kubectl /usr/local/bin/
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube
minikube start --driver=docker
```

## Genere un nuevo pod utilizando la línea de comandos utilizando la imagen ‘alpine’ de nginx. Mediante asignación de puerto, port forwarding y navegador web, compruebe que es capaz de acceder a su servidor web.

Creamos el pod con `kubectl run`, asignándole el puerto 80, y redirigimos el
puerto 8080 del anfitrión al 80 del pod con `kubectl port-forward`:

```{titulo="actividades.sh 1" include="practica3/doc/development/salidas/k8s_actividad1.txt"}
```

Si entramos en el navegador en `http://localhost:8080` aparece el servidor web:

![](practica3/doc/development/capturas/k8s_1_navegador.png){width="75%"}

## A través de un manifiesto YAML genere un nuevo pod con el label “app:server”, de nuevo, utilizando la imagen ‘alpine de nginx. Seguidamente, genere un ReplicaSet a través de manifiesto YAML, de manera que adopte el pod que acaba de crear. ¿Cómo puede saber qué pod está gestionado por el ReplicaSet?

Primero creamos el pod con el siguiente manifiesto y `kubectl apply`:

```{include="practica3/parte3-kubernetes/manifiestos/2-pod-server.yaml"}
```

Para que el ReplicaSet adopte el pod, su selector busca la misma etiqueta,
`app: server`, y pedimos una sola réplica:

```{include="practica3/parte3-kubernetes/manifiestos/2-rs-server.yaml"}
```

Al aplicarlo, el ReplicaSet encuentra ya un pod con la etiqueta `app=server` y
no crea ninguno nuevo: tiene 1 réplica deseada y 1 lista, que es nuestro pod
`manual-server`. El pod `nginx-pod` de la actividad anterior tiene otra
etiqueta (`run=nginx-pod`) y no le afecta:

![](practica3/doc/development/capturas/recortes/k8s_2_replicaset.png)

![](practica3/doc/development/capturas/k8s_2_ownerreferences.png)

Sabemos qué pod gestiona el ReplicaSet porque, al adoptarlo, Kubernetes añade
al pod el campo `metadata.ownerReferences`, que apunta al ReplicaSet. Lo vemos
con `kubectl get pod -o jsonpath` o en la línea `Controlled By` de `kubectl
describe pod`: `ReplicaSet/rs-server`.

## Actualice el manifiesto YAML del ReplicaSet para que incluya dos réplicas de un pod, con dos contenedores cada uno. Tras su aplicación, ¿cree que la actualización ha sido correcta? Si no, ¿qué está pasando y cómo podría solucionarse de manera manual?

Actualizamos el manifiesto a 2 réplicas y añadimos un segundo contenedor,
`comprobador`, un busybox que cada 10 segundos pide la página a nginx por
`localhost`, ya que los contenedores de un pod comparten la red:

```{include="practica3/parte3-kubernetes/manifiestos/3-rs-server.yaml"}
```

Tras aplicarlo con `kubectl apply`, el ReplicaSet crea un único pod nuevo
(`rs-server-qfqzf`, 2/2) con los dos contenedores, pero `manual-server` sigue
con un solo contenedor (1/1):

![](practica3/doc/development/capturas/recortes/k8s_3_actualizacion.png)

La actualización no ha sido correcta: el ReplicaSet sólo se encarga de que haya
el número de réplicas pedido, y crea las que faltan con la plantilla nueva,
pero no modifica los pods que ya existen. Para solucionarlo de manera manual
borramos el pod antiguo; el ReplicaSet detecta que falta una réplica y la crea
con la plantilla nueva. Así quedan los dos pods con los dos contenedores, y el
registro del `comprobador` muestra que llega a nginx:

![](practica3/doc/development/capturas/recortes/k8s_3_solucion.png)

## Cree un Deployment en el que se mantengan 3 réplicas de un pod, con un contenedor que despliegue la imagen ‘alpine’ de nginx. Seguidamente, realice una actualización del manifiesto YAML del deployment para que el contenedor utilice una imagen ‘alpine’ de python 3.6. Acuérdese de anotar convenientemente el cambio que se ha realizado. Compruebe en los logs cómo se ha ido realizando la actualización.

Creamos el Deployment con el siguiente manifiesto. La anotación
`kubernetes.io/change-cause` describe la versión y queda en el historial;
`minReadySeconds` hace que un pod nuevo sólo cuente como disponible si sigue
listo 10 segundos:

```{include="practica3/parte3-kubernetes/manifiestos/4-deployment-v1.yaml"}
```

![](practica3/doc/development/capturas/recortes/k8s_4_deployment.png)

Para actualizarlo modificamos el manifiesto: cambiamos la imagen a
`python:3.6-alpine` y la anotación, y lo aplicamos con `kubectl apply`:

![](practica3/doc/development/capturas/recortes/k8s_4_actualizacion.png)

Los eventos del Deployment muestran cómo se realiza la actualización: crea un
ReplicaSet nuevo y lo escala de 0 a 1 pod, mientras el antiguo sigue con 3. El
pod nuevo termina nada más arrancar (`Completed`, con reinicios), porque la
imagen de Python sólo contiene el intérprete y no hay ningún servicio que
mantener en marcha, así que nunca llega a estar disponible. Como el Deployment
sólo retira réplicas antiguas cuando las nuevas están disponibles, la
actualización se queda detenida (`rollout status` no termina) y las 3 réplicas
de nginx siguen dando servicio.

## De nuevo, actualice el manifiesto YAML pasando ahora a una imagen ‘alpine’ de python 3.7. Compruebe ahora que todas las versiones están correctamente anotadas en el historial de versiones y despliegue de nuevo la primera versión del deployment, sin modificar el manifiesto YAML.

Modificamos de nuevo el manifiesto, con la imagen `python:3.7-alpine` y su
anotación, y lo aplicamos. `kubectl rollout history` muestra las tres
versiones con su anotación:

![](practica3/doc/development/capturas/k8s_5_historial.png)

Para volver a la primera versión sin modificar el manifiesto usamos `kubectl
rollout undo deployment/web --to-revision=1`. El Deployment vuelve a la
plantilla de la revisión 1: retira el pod de Python y quedan las 3 réplicas de
nginx en `Running`. En el historial, la revisión 1 pasa a ser la 4. kubectl
avisa de que el manifiesto aplicado ya no coincide con lo desplegado:

![](practica3/doc/development/capturas/recortes/k8s_5_rollback.png)

Esto demuestra que el Deployment es superior al ReplicaSet para gestionar
aplicaciones: actualiza los pods de forma progresiva, mantiene el servicio si
la nueva versión falla y permite volver a cualquier versión anterior.

# Anexo

[1] Linux Containers, "LXC - Introduction". [En línea]. Disponible: https://linuxcontainers.org/lxc/introduction/

[2] GISAI, "SSR-master-server", GitHub. [En línea]. Disponible: https://github.com/gisai/SSR-master-server

[3] Docker, "Install Docker Engine on Ubuntu". [En línea]. Disponible: https://docs.docker.com/engine/install/ubuntu/

[4] Docker, "Bridge network driver". [En línea]. Disponible: https://docs.docker.com/engine/network/drivers/bridge/

[5] FRRouting, "Static Route Commands (staticd)". [En línea]. Disponible: https://docs.frrouting.org/en/latest/static.html

[6] FRRouting, "frrouting/frr", Docker Hub. [En línea]. Disponible: https://hub.docker.com/r/frrouting/frr

[7] Docker, "Fluentd logging driver". [En línea]. Disponible: https://docs.docker.com/engine/logging/drivers/fluentd/

[8] Fluentd, "out_file - Output Plugins". [En línea]. Disponible: https://docs.fluentd.org/output/file

[9] Kubernetes, "minikube start". [En línea]. Disponible: https://minikube.sigs.k8s.io/docs/start/

[10] Kubernetes, "Deployments". [En línea]. Disponible: https://kubernetes.io/docs/concepts/workloads/controllers/deployment/
