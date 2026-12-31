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
<https://github.com/PabloElviraCalatayud/AGR>, en la carpeta `3_Practica`: un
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
adicional, puede desplegar varias instancias con un balanceador delante. Estas
son las funciones de `desplegar_lxc.sh` (completo en el repositorio) que crean
cada contenedor e instalan en él el servidor:

```{.bash include="3_Practica/1_Parte/codigo/desplegar_lxc.sh" desde="^crear_contenedor%(%)" antes="^crear_balanceador%(%)"}
```

El script automatiza todo el despliegue:

- Preparación del anfitrión: instala LXC si hace falta y arranca su red (`lxcbr0`, 10.0.3.0/24). Si NetworkManager ha adoptado el puente y le ha quitado su ruta, lo deja sin gestionar y repone la ruta. Como Docker deja en DROP el reenvío del cortafuegos, instala un servicio systemd que añade en cada arranque reglas en la cadena `DOCKER-USER`, para que los contenedores tengan salida a Internet, y comprueba que no esté desplegada la RED 3 del laboratorio, que usa la misma subred.
- Creación: cada contenedor se crea con `lxc-create -t download` desde la imagen de Ubuntu 22.04, con arranque automático junto al anfitrión (`lxc.start.auto`), y se arranca con `lxc-start`; el script espera a que tenga dirección IP y DNS.
- Instalación: la función `dentro` ejecuta los comandos en el contenedor con `lxc-attach`. Instala Node.js 22, clona el servidor, instala sus dependencias y lo deja como servicio systemd (`ssr-server`) con un usuario sin privilegios. Se lanza con `node app.js`, porque `npm start` necesita `nodemon`, que no está entre sus dependencias, y abre dos veces el puerto 3000 (`EADDRINUSE`).
- Varias instancias: `crear -n N` crea los contenedores `web1` a `webN` y un contenedor `lb` con nginx, que reparte las peticiones e indica en la cabecera `X-Instancia` qué instancia ha respondido.
- Pruebas: `probar` comprueba que cada instancia está activa, responde dentro del contenedor y desde el anfitrión y guarda datos (`/record`), y muestra el reparto del balanceador.

Hemos desplegado tres instancias con el balanceador con el siguiente comando:

```
sudo ./desplegar_lxc.sh crear -n 3
```

Al terminar, el script muestra los contenedores en marcha con su dirección en
la red de LXC, y el balanceador escucha en el puerto 80 (izquierda). Desde el
navegador del anfitrión accedemos al servidor web de la primera instancia, en
`http://10.0.3.126:3000/` (derecha):

![](3_Practica/1_Parte/documentacion/capturas/lxc_estado.png){width="50%"} ![](3_Practica/1_Parte/documentacion/capturas/lxc_web.png){width="48%"}

# Despliegue de una red definida por software usando Docker {.continua}

Se nos ha pedido desarrollar un script que despliegue con Docker la red del
laboratorio 3103:

![](3_Practica/documentacion/entregables/src/img/red_enunciado.png){width="42%"}

El script debe generar el fichero Docker Compose, instalar FRR en los routers
con las rutas estáticas necesarias para la conectividad global, desplegar un
servicio web en el servidor y activar fluentd para recoger los registros de FRR.

## Plan de numeración

Hemos seguido el plano del laboratorio 3103, el mismo que en la práctica 2: 4
routers (RA, RB, RC y RD), el servidor web SRV (10.100.0.11) y un PC en cada
red inferior (10.0.N.10). El anfitrión hace de PC del profesor (10.200.0.2).

Cada red es una red bridge de Docker [4], con un puente `dk-<red>` en el
anfitrión. Docker reserva una dirección de cada red para el puente, así que los
enlaces entre routers son /29 en lugar de /30, con las direcciones .1 y .2 del
plano. En la red del profesor, esa dirección es la del anfitrión (10.200.0.2);
en las demás se le quita y el anfitrión llega al laboratorio a través de RA:

![](3_Practica/documentacion/entregables/src/img/topologia_docker.png){width="66%"}

## Tablas de enrutamiento

Como en la práctica 2, RC y RD sólo necesitan una ruta por defecto hacia RB,
el único que conoce las redes de cada rama, y RB tiene la suya hacia RA. RA, en
cambio, tiene rutas concretas hacia RB y ninguna por defecto: si la tuviera
hacia RB, un destino de fuera del laboratorio iría y vendría entre RA y RB
hasta agotar el TTL. Son 13 rutas estáticas en FRR [5]:

| Router | Destino | Siguiente salto |
|---|---|---|
| RA | 10.0.1.0/24 a 10.0.4.0/24 | 10.1.0.2 (RB) |
| RA | 10.2.0.0/29 y 10.3.0.0/29 | 10.1.0.2 (RB) |
| RB | 10.0.1.0/24 y 10.0.2.0/24 | 10.2.0.2 (RC) |
| RB | 10.0.3.0/24 y 10.0.4.0/24 | 10.3.0.2 (RD) |
| RB | 0.0.0.0/0 | 10.1.0.1 (RA) |
| RC | 0.0.0.0/0 | 10.2.0.1 (RB) |
| RD | 0.0.0.0/0 | 10.3.0.1 (RB) |

El script escribe estas rutas (`ip route <destino> <siguiente salto>`) en el
`routers/<router>/frr.conf` de cada router, que también activa el registro de FRR.

## Script de despliegue

Nuestro script de Python, `despliegue.py`, está completo en el repositorio. El
plan de numeración se define una sola vez, en los diccionarios `REDES` (cada
red, con su subred y la dirección del anfitrión) y `CONTENEDORES` (papel,
direcciones y rutas de cada contenedor). A partir de ellos, `generar_compose`
construye el Docker Compose, que se escribe en YAML con PyYAML:

```{.python include="3_Practica/2_Parte/codigo/despliegue.py" desde="^def generar_compose" antes="^def cmd_generar"}
```

Cada router tiene sus tres redes con su dirección fija (`ipv4_address`), la
imagen oficial de FRR 8.4 [6], los permisos de red que necesita (`NET_ADMIN`),
el reenvío IP activado (`sysctls`) y su `frr.conf` montado como volumen. Cada
red es de tipo `bridge`, con su subred, el nombre de su puente y la dirección
reservada para el anfitrión. Además:

- La orden `generar` escribe también el `frr.conf` de cada router, con sus rutas estáticas, y la configuración de fluentd.
- Docker 28 y posteriores descartan los paquetes dirigidos a un contenedor que no llegan por la red de ese contenedor, que son justo los que reenvían los routers (por ejemplo, un ping de RA a 10.2.0.1, la dirección de RB en el enlace con RC). Por eso las redes del laboratorio desactivan esa protección (`gateway_mode_ipv4: nat-unprotected`).
- El script de arranque de los routers quita la ruta por defecto que pone Docker, arranca FRR (zebra y staticd), aplica `frr.conf` con `vtysh -b` y vuelca el registro de FRR a la salida estándar.
- La imagen del servidor se construye desde `node:22-alpine` con SSR-master-server. Los PCs usan `alpine`, cuyo busybox ya incluye `ip`, `ping`, `traceroute` y `wget`. Al arrancar, ambos ponen su ruta por defecto hacia su router.
- El script da al anfitrión rutas hacia el laboratorio a través de RA, después de comprobar que su dirección no esté ya en uso, por ejemplo por la red de la práctica 2.

## Recogida de datos con fluentd

Para recoger los datos de los servicios Free Range Routing hemos añadido al
Docker Compose el contenedor `fluentd` [8], que escucha en el puerto 24224 del
anfitrión. Los routers y el servidor web usan el *logging driver* `fluentd` de
Docker [7], que envía a fluentd todo lo que el contenedor escribe en su salida
estándar, con la etiqueta `frr.<router>` o `web.<contenedor>`. Los routers
esperan a que fluentd acepte conexiones (`healthcheck` y `depends_on`) para no
perder sus primeros registros. Según su configuración (`fluentd/fluent.conf`),
fluentd guarda un fichero por router y por día en `logs/frr/<router>.<fecha>.log`.

## Despliegue y plan de pruebas

Para desplegar la red y lanzar el plan de pruebas introducimos los siguientes
comandos:

```
cd 3_Practica/2_Parte/codigo
sudo ./despliegue.py crear
sudo ./despliegue.py probar --informe /tmp/pruebas_docker.txt
sudo ./despliegue.py logs
```

El plan de pruebas comprueba la conectividad global en seis bloques: el ping
del anfitrión a todas las direcciones de los contenedores y su acceso al
servidor web, el `traceroute` a cada PC, el ping a las 18 direcciones de la red
y el acceso web desde cada contenedor, un `traceroute` a un destino de fuera
del laboratorio (RA debe responder que es inalcanzable, sin bucles), las tablas
de FRR de los routers y los datos guardados por fluentd. El resultado son 41
pruebas correctas de 41 (izquierda), y el anfitrión accede al servidor web en
`http://10.100.0.11:3000/` atravesando RA (derecha):

![](3_Practica/documentacion/capturas_memoria/docker_crear_probar.png){width="46%"} ![](3_Practica/2_Parte/documentacion/capturas/docker_web.png){width="52%"}

Los contenedores en marcha, con fluentd en estado `healthy`:

![](3_Practica/2_Parte/documentacion/capturas/docker_ps.png)

El `traceroute` desde el anfitrión hasta PC4 pasa por RA, RB y RD, el camino
de las tablas de enrutamiento, y la tabla de RB tiene sus 5 rutas estáticas
instaladas (`S>*`):

```{.listado titulo="/tmp/pruebas_docker.txt (extracto)"}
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

```{include="3_Practica/2_Parte/documentacion/salidas/logs_fluentd_ra.txt"}
```

## Configuraciones adicionales

Además de lo pedido, el anfitrión es un equipo más de la red (el PC
Profesor), sin dirección en las demás redes del laboratorio; fluentd recoge también
los registros del servidor web; los routers esperan a que fluentd esté listo;
todos los contenedores se reinician solos si fallan (`restart: unless-stopped`)
y el script comprueba automáticamente la conectividad, las rutas y los datos de
fluentd.

# Monitorización y gestión de SDN usando Kubernetes

Para esta parte hemos usado minikube [9], que crea un clúster de Kubernetes
local dentro de un contenedor de Docker. El script `actividades.sh` instala
kubectl y minikube, arranca el clúster (`minikube start --driver=docker`) y
ejecuta paso a paso cada actividad, mostrando cada comando antes de
ejecutarlo. Los manifiestos YAML están en la carpeta `manifiestos`.

## Genere un nuevo pod utilizando la línea de comandos utilizando la imagen ‘alpine’ de nginx. Mediante asignación de puerto, port forwarding y navegador web, compruebe que es capaz de acceder a su servidor web.

Creamos el pod con `kubectl run`, asignándole el puerto 80, y redirigimos el
puerto 8080 del anfitrión al 80 del pod con `kubectl port-forward`:

```{titulo="actividades.sh 1" include="3_Practica/3_Parte/documentacion/salidas/k8s_actividad1.txt" desde="^%$ kubectl run"}
```

Si entramos en el navegador en `http://localhost:8080` aparece el servidor web:

![](3_Practica/3_Parte/documentacion/capturas/k8s_1_navegador.png){width="50%"}

## A través de un manifiesto YAML genere un nuevo pod con el label “app:server”, de nuevo, utilizando la imagen ‘alpine de nginx. Seguidamente, genere un ReplicaSet a través de manifiesto YAML, de manera que adopte el pod que acaba de crear. ¿Cómo puede saber qué pod está gestionado por el ReplicaSet?

Primero creamos el pod con el siguiente manifiesto y `kubectl apply`:

```{include="3_Practica/3_Parte/codigo/manifiestos/2-pod-server.yaml"}
```

Para adoptar el pod, el selector del ReplicaSet busca la etiqueta `app: server`:

```{include="3_Practica/3_Parte/codigo/manifiestos/2-rs-server.yaml"}
```

Al aplicarlo, el ReplicaSet encuentra ya un pod con la etiqueta `app=server` y
no crea ninguno: tiene 1 réplica deseada y 1 lista, `manual-server`. El pod
`nginx-pod` de la actividad anterior tiene otra etiqueta y no le afecta:

![](3_Practica/3_Parte/documentacion/capturas/recortes/k8s_2_replicaset.png){width="90%"}

![](3_Practica/documentacion/capturas_memoria/k8s_2_ownerreferences.png){width="90%"}

Sabemos qué pod gestiona el ReplicaSet porque, al adoptarlo, Kubernetes añade
al pod el campo `metadata.ownerReferences`, que apunta al ReplicaSet. Lo vemos
con `kubectl get pod -o jsonpath` o en la línea `Controlled By` de `kubectl
describe pod`.

## Actualice el manifiesto YAML del ReplicaSet para que incluya dos réplicas de un pod, con dos contenedores cada uno. Tras su aplicación, ¿cree que la actualización ha sido correcta? Si no, ¿qué está pasando y cómo podría solucionarse de manera manual?

Actualizamos el manifiesto a 2 réplicas y añadimos un segundo contenedor,
`comprobador`, un busybox que cada 10 segundos pide la página a nginx por
`localhost`, ya que los contenedores de un pod comparten la red:

```{include="3_Practica/3_Parte/codigo/manifiestos/3-rs-server.yaml"}
```

Tras aplicarlo, el ReplicaSet crea un único pod nuevo (`rs-server-qfqzf`, 2/2)
con los dos contenedores, pero `manual-server` sigue con uno solo (1/1):

![](3_Practica/documentacion/capturas_memoria/k8s_3_actualizacion.png){width="90%"}

La actualización no ha sido correcta: el ReplicaSet sólo mantiene el número de
réplicas pedido y crea las que faltan con la plantilla nueva, pero no modifica
los pods que ya existen. Para solucionarlo de manera manual borramos el pod
antiguo, y el ReplicaSet lo vuelve a crear con la plantilla nueva. Así quedan
los dos pods con los dos contenedores, y el `comprobador` llega a nginx:

![](3_Practica/documentacion/capturas_memoria/k8s_3_solucion.png){width="90%"}

## Cree un Deployment en el que se mantengan 3 réplicas de un pod, con un contenedor que despliegue la imagen ‘alpine’ de nginx. Seguidamente, realice una actualización del manifiesto YAML del deployment para que el contenedor utilice una imagen ‘alpine’ de python 3.6. Acuérdese de anotar convenientemente el cambio que se ha realizado. Compruebe en los logs cómo se ha ido realizando la actualización.

Creamos el Deployment [10] con este manifiesto. La anotación
`kubernetes.io/change-cause` queda en el historial, y con `minReadySeconds` un
pod nuevo sólo cuenta como disponible si sigue listo 10 segundos:

```{include="3_Practica/3_Parte/codigo/manifiestos/4-deployment-v1.yaml"}
```

![](3_Practica/documentacion/capturas_memoria/k8s_4_deployment.png){width="90%"}

Para actualizarlo modificamos el manifiesto: cambiamos la imagen a
`python:3.6-alpine` y la anotación. La imagen de Python sólo trae el
intérprete, que sin terminal termina nada más arrancar, así que un pod con esa
imagen nunca llegaría a estar disponible y la actualización se quedaría
detenida. Por eso el contenedor lanza el servidor web de la biblioteca estándar
de Python en el puerto 80, el mismo que nginx:

```{include="3_Practica/3_Parte/codigo/manifiestos/4-deployment-v2.yaml" desde="^      containers:"}
```

Lo aplicamos con `kubectl apply` y seguimos la actualización con `kubectl
rollout status`. Los eventos del Deployment muestran cómo se realiza: crea un
ReplicaSet nuevo y, de pod en pod, lo escala de 0 a 3 mientras reduce el
antiguo de 3 a 0. Cada pod de nginx sólo se retira cuando el pod de Python que
lo sustituye lleva 10 segundos disponible, de modo que siempre hay 3 réplicas
dando servicio. Los registros (`kubectl logs deployment/web`) confirman que
Python sirve en el puerto 80:

![](3_Practica/documentacion/capturas_memoria/k8s_4_actualizacion.png){width="90%"}

## De nuevo, actualice el manifiesto YAML pasando ahora a una imagen ‘alpine’ de python 3.7. Compruebe ahora que todas las versiones están correctamente anotadas en el historial de versiones y despliegue de nuevo la primera versión del deployment, sin modificar el manifiesto YAML.

Aplicamos el manifiesto con la imagen `python:3.7-alpine` y su anotación, y
el Deployment sustituye de la misma forma los 3 pods de Python 3.6 por otros de
Python 3.7. `kubectl rollout history` muestra las tres versiones con su
anotación:

![](3_Practica/documentacion/capturas_memoria/k8s_5_historial.png){width="90%"}

Para volver a la primera versión sin modificar el manifiesto usamos `kubectl
rollout undo deployment/web --to-revision=1`: el Deployment vuelve a escalar
el ReplicaSet de nginx y retira los pods de Python hasta quedar las 3 réplicas
de nginx. En el historial, la revisión 1 pasa a
ser la 4, y kubectl avisa de que el manifiesto aplicado ya no coincide:

![](3_Practica/documentacion/capturas_memoria/k8s_5_rollback.png){width="90%"}

Esto demuestra que el Deployment es superior al ReplicaSet: actualiza los pods
de forma progresiva sin cortar el servicio y permite volver atrás.

# Anexo {.continua}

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
