---
titulo: "Administración y Gestión de Redes"
subtitulo: "Migración de una red definida por software de Docker a Kubernetes"
subtitulo2: "Práctica 4"
participantes:
  - "Pablo, Elvira Calatayud"
---

# Configuración previa necesaria

Para el desarrollo de esta práctica hemos usado nuestro propio equipo: un AMD
Ryzen 7 7700X con 30 GiB de RAM y Ubuntu 26.04. Necesitamos los siguientes
requisitos instalados, los mismos que en la tercera parte de la práctica 3:

- Docker Engine, desde el repositorio oficial de Docker. minikube lo usa para crear el nodo del clúster, así que nuestro usuario tiene que pertenecer al grupo `docker`.
- kubectl y minikube [5]. Creamos un clúster nuevo, con el perfil `p4`, para no tocar el de la práctica 3.
- curl, con el que el script descarga los plugins CNI de referencia.

Comprobamos la instalación con los siguientes comandos:

```
docker ps
kubectl version --client
minikube version
```

Todo el código de la práctica está en el repositorio
<https://github.com/PabloElviraCalatayud/AGR>, en la carpeta `4_Practica`: los
manifiestos en `codigo/manifiestos` y el script `codigo/despliegue.sh`, que los
aplica en orden y ejecuta el plan de validación.

# Migración de la red del laboratorio 3103 a Kubernetes

Se nos pide desplegar en Kubernetes la misma red definida por software que
desplegamos con Docker en la práctica 3, la del laboratorio 3103:

![](4_Practica/documentacion/entregables/src/img/red_enunciado.png){width="42%"}

Cada equipo debe ser un pod definido en un manifiesto, y las redes deben
crearse con Multus [1] y las NetworkAttachmentDefinition (NAD) necesarias.

## Pasos de la migración

En Kubernetes cada pod tiene una única interfaz, `eth0`, en la red del clúster,
que es plana: todos los pods se ven entre sí sin routers. Para tener las ocho
redes del laboratorio usamos Multus, un plugin CNI que llama a otros plugins
para añadir más interfaces a un pod. Cada red adicional se describe con un
objeto NetworkAttachmentDefinition [2], y cada pod pide en la anotación
`k8s.v1.cni.cncf.io/networks` las redes a las que se conecta, con el nombre de
la interfaz y su dirección. Así hemos traducido cada elemento del Docker
Compose de la práctica 3:

| Docker (práctica 3) | Kubernetes con Multus (práctica 4) |
|---|---|
| Red bridge de Docker (`dk-ab`) | NAD con el plugin `bridge` (puente `lab-ab` en el nodo) |
| `ipv4_address` de cada red | Anotación `k8s.v1.cni.cncf.io/networks` con `ips` |
| Contenedor de router con `NET_ADMIN` y `sysctls` | Pod con FRR privilegiado y un contenedor de herramientas |
| Volumen con `frr.conf` | ConfigMap `frr` montado con `subPath` |
| Imagen del servidor (Dockerfile) | Contenedores de inicio: `git clone` y `npm install` |
| Ruta por defecto hacia el router | Rutas a las redes del laboratorio (`eth0` conserva la del clúster) |
| Red del profesor y rutas en el anfitrión | `kubectl port-forward` |
| fluentd | `kubectl logs`, Prometheus y Grafana |

Los pasos que hemos seguido son:

1. Crear el clúster con minikube y kindnet como red principal (`eth0`), e instalar Multus [1] en su versión *thick* (un demonio por nodo) con su manifiesto oficial.
2. Copiar en el nodo los plugins CNI de referencia `bridge` y `static` [3][4], que usan nuestras NAD.
3. Convertir cada red del laboratorio en una NAD, con el mismo plan de numeración.
4. Pasar la configuración de FRR de cada router a un ConfigMap.
5. Escribir un pod por equipo, con su anotación de redes, y adaptar sus rutas.
6. Validar el despliegue con `curl`, `traceroute`, `tcpdump` y el resto de herramientas del plan de validación, y añadir la monitorización con Prometheus y Grafana.

## Plan de numeración

Mantenemos el plan de numeración del laboratorio 3103, el de las prácticas 2 y
3: 4 routers, el servidor web (10.100.0.11) y un PC en cada red inferior
(10.0.N.10). Hay dos diferencias con Docker:

- Docker reserva una dirección de cada red para el puente del anfitrión, por lo que en la práctica 3 los enlaces entre routers eran /29. Las NAD no dan dirección al puente (`isGateway: false`), así que los enlaces vuelven a ser /30, como en el plano.
- Las cuatro redes de usuarios son un único puente, `lab-lan`, con una VLAN por red (10, 20, 30 y 40), igual que el «switch con VLAN» del plano.

| Red | NAD y puente | Subred | Direcciones |
|---|---|---|---|
| Servidores | `srv`, `lab-srv` | 10.100.0.0/24 | RA .1, SRV .11 |
| Enlace RA-RB | `ab`, `lab-ab` | 10.1.0.0/30 | RA .1, RB .2 |
| Enlace RB-RC | `bc`, `lab-bc` | 10.2.0.0/30 | RB .1, RC .2 |
| Enlace RB-RD | `bd`, `lab-bd` | 10.3.0.0/30 | RB .1, RD .2 |
| RED 1 a RED 4 | `red1` a `red4`, `lab-lan` (VLAN 10 a 40) | 10.0.N.0/24 | router .1, PC .10 |

La interfaz de cada pod se llama como su red, lo que facilita leer las tablas
de rutas y las capturas de `tcpdump`. La sonda de la monitorización está en la
RED 1, con la dirección 10.0.1.20:

![](4_Practica/documentacion/entregables/src/img/topologia_k8s.png){width="66%"}

La red de servidores, 10.100.0.0/24, está dentro del rango que Kubernetes usa
por defecto para los servicios (10.96.0.0/12). Para evitar el solapamiento
creamos el clúster con `--service-cluster-ip-range=10.96.0.0/16`.

## Redes con Multus

Cada red es una NAD en el fichero `02-redes.yaml`. Estas son la red de
servidores y la RED 1:

```{include="4_Practica/codigo/manifiestos/02-redes.yaml" desde="^# Red srv:" antes="^%-%-%-"}
```

```{include="4_Practica/codigo/manifiestos/02-redes.yaml" desde="^# Red red1:" antes="^%-%-%-"}
```

El plugin `bridge` [3] crea el puente en el nodo y un par veth por cada pod:
un extremo es la interfaz del pod y el otro un puerto del puente. Con `vlan`,
ese puerto es de acceso de la VLAN de su red, de modo que RED 1 y RED 2
comparten puente pero no se ven a nivel 2. El IPAM `static` [4] con la
capacidad `ips` toma la dirección de la anotación de cada pod. Ninguna red hace
NAT (`ipMasq: false`): el tráfico entre redes lo encaminan los routers.

Al probarlo encontramos un problema: minikube arranca el nodo con
`br_netfilter` activo, así que los paquetes IP que cruzan los puentes pasan por
el cortafuegos del nodo (reglas de kube-proxy, kindnet y Docker), que los
descarta. La resolución ARP funcionaba, pero ni dos vecinos de un mismo enlace
se veían. Como kindnet no usa puentes (encamina cada pod por su interfaz), el
script pone `bridge-nf-call-iptables` a 0 en el nodo antes de crear y de probar
el laboratorio.

## Routers

En Docker los routers RB, RC y RD tenían una ruta por defecto. En Kubernetes
cada pod conserva la ruta por defecto de `eth0`, la del clúster, así que las
rutas van a las redes del laboratorio. La red 10.0.0.0/14 agrupa las cuatro
redes de usuarios (10.0.1-4.0/24) y los tres enlaces (10.1-3.0.0/30):

| Router | Destino | Siguiente salto |
|---|---|---|
| RA | 10.0.0.0/14 | 10.1.0.2 (RB) |
| RB | 10.100.0.0/24 | 10.1.0.1 (RA) |
| RB | 10.0.1.0/24 y 10.0.2.0/24 | 10.2.0.2 (RC) |
| RB | 10.0.3.0/24 y 10.0.4.0/24 | 10.3.0.2 (RD) |
| RB | 10.0.0.0/14 | `reject` (red inexistente) |
| RC y RD | 10.0.0.0/14 y 10.100.0.0/24 | 10.2.0.1 y 10.3.0.1 (RB) |

La ruta `reject` de RB evita el bucle que tenían las rutas por defecto de
Docker: un destino del laboratorio que no existe, como 10.0.5.10, ya no va y
viene entre RA y RB hasta agotar el TTL, sino que RB responde que es
inalcanzable. Las rutas están en el ConfigMap `frr` de `03-routers.yaml`, junto
con el script de arranque común. Este es el pod de RB:

```{include="4_Practica/codigo/manifiestos/03-routers.yaml" desde="^# Router RB" antes="^%-%-%-"}
```

El contenedor `frr` usa la misma imagen de FRR 8.4 que en Docker [6]. Es
privilegiado para activar el reenvío de paquetes (`ip_forward`) en el pod y
desactivar el filtro de camino inverso. Su script de arranque lanza FRR y
aplica `frr.conf` con `vtysh -b`. El pod está listo cuando FRR ha instalado sus
rutas estáticas en el kernel (`readinessProbe`). El contenedor `herramientas`,
con netshoot [12], comparte la red del pod y trae `tcpdump` para observar las
interfaces del router.

## Servidor web y PCs

En Docker la imagen del servidor se construía con un Dockerfile. En Kubernetes
no hace falta construir ni subir imágenes al clúster: el pod prepara la
aplicación con dos contenedores de inicio [10] que comparten un volumen
`emptyDir`, uno descarga SSR-master-server [7] y otro instala sus
dependencias. Después arranca el servidor:

```{include="4_Practica/codigo/manifiestos/04-servidor.yaml" desde="^spec:"}
```

Los PCs usan netshoot, que incluye todas las herramientas del plan de
validación (`ping`, `traceroute`, `curl`, `tcpdump`). Al arrancar añaden las
rutas hacia el resto del laboratorio por su router:

```{include="4_Practica/codigo/manifiestos/05-pcs.yaml" desde="^# PC1 " antes="^%-%-%-"}
```

## Script de despliegue

El script `despliegue.sh` aplica los manifiestos en orden y agrupa las órdenes
de la práctica. `preparar` arranca minikube, copia los plugins CNI al nodo e
instala Multus:

```{.bash include="4_Practica/codigo/despliegue.sh" desde="^preparar%(%)" antes="^crear%(%)"}
```

`crear` aplica el espacio de nombres `lab3103`, las redes y los pods, y espera
a que todos estén listos. `estado` muestra los pods y las direcciones que les
ha asignado Multus, leídas de la anotación `network-status`. Además, `consola`
abre `vtysh` en un router, `enlace` simula la caída de un enlace y `destruir`
borra el espacio de nombres. Para desplegar la red introducimos estos comandos:

```
cd 4_Practica/codigo
./despliegue.sh preparar
./despliegue.sh crear
```

Multus queda instalado como un DaemonSet en `kube-system`:

![](4_Practica/documentacion/capturas/k8s_preparar.png){width="90%"}

Los diez pods del laboratorio están listos, cada uno con sus interfaces del
laboratorio además de `eth0`:

![](4_Practica/documentacion/capturas/k8s_crear_estado.png){width="90%"}

# Plan de validación

Para confirmar que la red funciona hemos preparado un plan de validación en
once bloques, que ejecuta `./despliegue.sh probar`. Cada prueba se lanza dentro
del pod correspondiente con `kubectl exec`:

| Bloque | Herramienta | Qué comprueba |
|---|---|---|
| 1. Interfaces | `ip addr` | Cada pod tiene sus interfaces de Multus con la dirección del plan |
| 2. Conectividad | `ping` | Cada pod llega a las 16 direcciones del laboratorio |
| 3. Servicio web | `curl` | Los PCs reciben la página (HTTP 200) y el servidor guarda datos (`/record`) |
| 4. Caminos | `traceroute` | Cada PC llega al servidor por su router, RB y RA |
| 5. Destino inexistente | `traceroute` | RB responde que 10.0.5.10 es inalcanzable, sin bucles |
| 6. VLAN | `ip addr` y `ping` | Un PC de la RED 1 no llega a la RED 2 a nivel 2 aunque comparten puente |
| 7. Tráfico | `tcpdump` | La petición y la respuesta entre PC3 y el servidor cruzan el enlace RB-RD |
| 8. Tablas de rutas | `vtysh` | Cada router tiene instaladas sus rutas estáticas (`S>*`) |
| 9. Registro de FRR | `kubectl logs` | FRR ha arrancado todos sus demonios |
| 10. Acceso del anfitrión | `kubectl port-forward` y `curl` | El anfitrión llega al servidor web |
| 11. Monitorización | Prometheus | Las 17 sondas de la red son correctas |

La prueba de la VLAN da a PC1 una dirección de la RED 2 en su interfaz y
comprueba que no llega a PC2: si las dos redes compartieran el puente sin
VLAN, el ping respondería. Para lanzar el plan y guardar el informe usamos:

```
./despliegue.sh probar -i informe.txt
```

El resultado son 47 pruebas correctas de 47 (las 46 primeras sin la
monitorización):

![](4_Practica/documentacion/capturas/k8s_probar.png){width="90%"}

Además de las pruebas automáticas, comprobamos a mano las piezas de la red.
Las NAD del espacio de nombres y las interfaces de RB, con el nombre de cada
red:

![](4_Practica/documentacion/capturas/k8s_nad.png){width="90%"}

El puente `lab-lan` del nodo, con cada puerto en la VLAN de su red (`bridge
vlan show`), demuestra que las cuatro redes de usuarios comparten switch:

![](4_Practica/documentacion/capturas/k8s_vlan.png){width="90%"}

El `traceroute` de PC4 al servidor pasa por RD, RB y RA, el camino de las
tablas de rutas, y `tcpdump` en la interfaz `bd` de RB muestra los paquetes
cruzando el enlace RB-RD:

![](4_Practica/documentacion/capturas/k8s_traceroute_tcpdump.png){width="90%"}

Desde el anfitrión accedemos al servidor web con `kubectl port-forward`, que
sustituye a la red del profesor de la práctica 3:

![](4_Practica/documentacion/capturas/k8s_web.png){width="60%"}

# Monitorización con Prometheus y Grafana

Como trabajo adicional hemos añadido a la red un sistema de monitorización,
con los manifiestos de `codigo/manifiestos/monitorizacion`. Tiene tres partes:

- La sonda: el exportador blackbox de Prometheus [8], en un pod conectado a la RED 1 (10.0.1.20) como un PC más, así que sus sondas recorren los mismos caminos que el tráfico de los usuarios. Hace un ping a cada una de las 16 direcciones del laboratorio y una petición HTTP al servidor.
- Prometheus [9], en la red del clúster, que cada 5 segundos pide las sondas al exportador y guarda los resultados: `probe_success` (1 si el destino responde) y los tiempos de cada sonda.
- Grafana [11], con el origen de datos y el panel «Laboratorio 3103» ya preparados al arrancar, sin configuración manual.

Prometheus convierte cada dirección de su lista en el parámetro `target` de la
petición a la sonda. Este es el trabajo de los pings, con las primeras
direcciones:

```{include="4_Practica/codigo/manifiestos/monitorizacion/2-prometheus.yaml" desde="^      %- job_name: icmp" antes="10%.1%.0%.2"}
```

Lo desplegamos con `./despliegue.sh monitorizacion`, que redirige Grafana al
puerto 3001 del anfitrión. El panel muestra las 16 direcciones que responden,
el estado del servidor web, el alcance de cada dirección a lo largo del tiempo
y los tiempos de los pings y de cada fase de la petición HTTP:

![](4_Practica/documentacion/capturas/k8s_grafana.png){width="90%"}

Para comprobar que la monitorización detecta los fallos, simulamos la caída del
enlace RB-RD con `./despliegue.sh enlace rb bd down`. RB pierde sus rutas hacia
la RED 3 y la RED 4, y a los pocos segundos el panel muestra que dejan de
responder 5 direcciones: la de RD en el enlace, las de RD en la RED 3 y la RED 4
y los PCs 3 y 4. Al levantar el enlace, FRR vuelve a instalar las rutas y el
panel se recupera:

![](4_Practica/documentacion/capturas/k8s_grafana_caida.png){width="90%"}

# Anexo {.continua}

[1] Kubernetes Network Plumbing Working Group, "Multus CNI", GitHub. [En línea]. Disponible: https://github.com/k8snetworkplumbingwg/multus-cni

[2] Kubernetes Network Plumbing Working Group, "Kubernetes Network Custom Resource Definition De-facto Standard". [En línea]. Disponible: https://github.com/k8snetworkplumbingwg/multi-net-spec

[3] CNI, "bridge plugin". [En línea]. Disponible: https://www.cni.dev/plugins/current/main/bridge/

[4] CNI, "static IP address management plugin". [En línea]. Disponible: https://www.cni.dev/plugins/current/ipam/static/

[5] Kubernetes, "minikube start". [En línea]. Disponible: https://minikube.sigs.k8s.io/docs/start/

[6] FRRouting, "Static Route Commands (staticd)". [En línea]. Disponible: https://docs.frrouting.org/en/latest/static.html

[7] GISAI, "SSR-master-server", GitHub. [En línea]. Disponible: https://github.com/gisai/SSR-master-server

[8] Prometheus, "Blackbox exporter", GitHub. [En línea]. Disponible: https://github.com/prometheus/blackbox_exporter

[9] Prometheus, "Configuration". [En línea]. Disponible: https://prometheus.io/docs/prometheus/latest/configuration/configuration/

[10] Kubernetes, "Init Containers". [En línea]. Disponible: https://kubernetes.io/docs/concepts/workloads/pods/init-containers/

[11] Grafana Labs, "Provision Grafana". [En línea]. Disponible: https://grafana.com/docs/grafana/latest/administration/provisioning/

[12] N. Kabar, "netshoot: a Docker + Kubernetes network trouble-shooting swiss-army container", GitHub. [En línea]. Disponible: https://github.com/nicolaka/netshoot
