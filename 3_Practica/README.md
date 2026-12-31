# Práctica 3 – Contenedores: LXC, Docker (SDN) y Kubernetes

La memoria está en `documentacion/entregables/memoria.pdf`. El documento
`documentacion/entregables/explicacion_detallada.pdf` explica con detalle cada parte:
los conceptos, cada bloque de los scripts, los ficheros generados, las
pruebas y los problemas encontrados. Para hacer la práctica a mano, orden a
orden y sacando las capturas de cada paso, está
`documentacion/entregables/guia_paso_a_paso.pdf`.

```
3_Practica/
├── README.md
├── documentacion/              documentos de toda la práctica
│   ├── entregables/            memoria (Word y PDF), explicación detallada y guía paso a paso (PDF), cómo ejecutar
│   │   └── src/                fuentes Markdown, imágenes y herramientas de generación
│   ├── enunciado/              enunciado de la práctica
│   ├── capturas_memoria/       capturas recortadas que usa la memoria
│   └── build_pdf.sh            regenera los PDF de esta práctica
├── 1_Parte/                    LXC
│   ├── codigo/
│   │   └── desplegar_lxc.sh    Servidor web Node.js en contenedores LXC (+ balanceador)
│   └── documentacion/          capturas
├── 2_Parte/                    Docker (red del laboratorio 3103)
│   ├── codigo/
│   │   ├── despliegue.py       Genera docker-compose.yml y despliega la red del laboratorio 3103
│   │   ├── docker-compose.yml  (generado) 4 routers FRR, servidor web, 4 PC y fluentd
│   │   ├── routers/            (generado) frr.conf de cada router, vtysh.conf, arranque.sh
│   │   ├── servidor/Dockerfile (generado) imagen del servidor web
│   │   └── fluentd/fluent.conf (generado) recogida de registros
│   └── documentacion/          capturas y salidas de las pruebas
└── 3_Parte/                    Kubernetes
    ├── codigo/
    │   ├── actividades.sh      Ejecuta paso a paso las 5 actividades del enunciado
    │   └── manifiestos/        Pod, ReplicaSet y Deployment (YAML)
    └── documentacion/          capturas y salida de la actividad 1
```

## Parte 1 – LXC

Contenedor Ubuntu 22.04 con Node.js 22 y
[SSR-master-server](https://github.com/gisai/SSR-master-server) como servicio
systemd en el puerto 3000. Con `-n N` crea N instancias (`web1`…`webN`) y un
contenedor `lb` con nginx que reparte las peticiones entre ellas.

```bash
cd 3_Practica/1_Parte/codigo
sudo ./desplegar_lxc.sh crear          # una instancia
sudo ./desplegar_lxc.sh crear -n 3     # tres instancias y el balanceador
sudo ./desplegar_lxc.sh probar
sudo ./desplegar_lxc.sh estado
sudo ./desplegar_lxc.sh destruir
```

LXC usa la red 10.0.3.0/24, que coincide con la RED 3 del laboratorio: no
despliegue a la vez la parte 2 (ni la red de la práctica 2). El script evita
que NetworkManager adopte `lxcbr0`, marca los contenedores para que arranquen
con el PC y crea una unidad de systemd que repone las reglas de `DOCKER-USER`
en cada arranque.

## Parte 2 – Red del laboratorio 3103 con Docker

Mismo plan de numeración que la práctica 2. Cada red es una red bridge de
Docker (`dk-<red>`); los enlaces entre routers son /29 porque Docker reserva una
dirección de cada red para el puente del anfitrión. El anfitrión es el PC
Profesor (10.200.0.2) y llega al laboratorio a través de RA. Los registros de
FRR (y del servidor web) se envían a fluentd y se guardan en `logs/`. RA no
tiene ruta por defecto (sólo rutas concretas hacia RB), para que un destino
desconocido no rebote entre RA y RB, y las redes usan
`gateway_mode_ipv4=nat-unprotected` para que Docker 28 o posterior no descarte
el tráfico encaminado entre redes.

```bash
cd 3_Practica/2_Parte/codigo
sudo ./despliegue.py crear             # genera, construye y arranca
sudo ./despliegue.py probar --informe /tmp/pruebas_docker.txt
sudo ./despliegue.py logs              # datos de FRR recogidos por fluentd
sudo ./despliegue.py consola rb        # vtysh en un router
sudo ./despliegue.py destruir
```

Requisitos: Docker con el plugin compose y `python3-yaml`. `probar` ejecuta 41
pruebas.

## Parte 3 – Kubernetes

```bash
cd 3_Practica/3_Parte/codigo
./actividades.sh preparar              # kubectl + minikube
PAUSA=1 ./actividades.sh todas         # las 5 actividades, con pausa para las capturas
./actividades.sh limpiar
```
