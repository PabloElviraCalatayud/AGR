# Práctica 4 – Migración de la red del laboratorio 3103 de Docker a Kubernetes

La red definida por software de la práctica 3 (cuatro routers FRR, el servidor
web y un PC en cada red de usuarios) desplegada en Kubernetes: cada equipo es
un pod y cada red una NetworkAttachmentDefinition de Multus. Las cuatro redes de
usuarios comparten un puente con una VLAN por red, como el «switch con VLAN» del
plano. Como trabajo adicional, la red se monitoriza con el exportador blackbox,
Prometheus y Grafana.

La memoria está en `documentacion/entregables/memoria.pdf` y las órdenes, con la
lista de capturas, en `documentacion/entregables/como_ejecutar.txt`.

```
4_Practica/
├── README.md
├── codigo/
│   ├── despliegue.sh              preparar, crear, probar, estado, consola, enlace, monitorizacion, destruir
│   └── manifiestos/
│       ├── 00-multus.yaml         Multus v4.3.2 (thick): CRD de las NAD y demonio por nodo
│       ├── 01-namespace.yaml      espacio de nombres lab3103
│       ├── 02-redes.yaml          8 NetworkAttachmentDefinition (plugin bridge, IPAM static)
│       ├── 03-routers.yaml        ConfigMap con la configuración de FRR y los pods ra, rb, rc y rd
│       ├── 04-servidor.yaml       pod srv: git clone + npm install en contenedores de inicio
│       ├── 05-pcs.yaml            pods pc1 a pc4 (netshoot)
│       └── monitorizacion/        sonda (blackbox exporter en la RED 1), Prometheus y Grafana
└── documentacion/
    ├── entregables/               memoria (Word y PDF) y cómo ejecutar
    │   └── src/                   fuente Markdown, diagrama y herramientas de generación
    ├── capturas/                  capturas de la memoria (provisionales hasta sacarlas)
    ├── enunciado/                 enunciado de la práctica
    └── build_pdf.sh               regenera la memoria
```

## Despliegue

```bash
cd 4_Practica/codigo
./despliegue.sh preparar            # minikube (perfil p4) con containerd y kindnet, plugins CNI y Multus
./despliegue.sh crear               # redes y pods del laboratorio
./despliegue.sh probar -i informe.txt
./despliegue.sh monitorizacion      # Grafana en http://localhost:3001
./despliegue.sh destruir
```

## Plan de numeración

| Red | NAD y puente | Subred | Direcciones |
|---|---|---|---|
| Servidores | `srv`, `lab-srv` | 10.100.0.0/24 | RA .1, SRV .11 |
| Enlace RA-RB | `ab`, `lab-ab` | 10.1.0.0/30 | RA .1, RB .2 |
| Enlace RB-RC | `bc`, `lab-bc` | 10.2.0.0/30 | RB .1, RC .2 |
| Enlace RB-RD | `bd`, `lab-bd` | 10.3.0.0/30 | RB .1, RD .2 |
| RED 1 a RED 4 | `red1` a `red4`, `lab-lan` (VLAN 10 a 40) | 10.0.N.0/24 | router .1, PC .10 (sonda 10.0.1.20) |

Cada pod conserva `eth0` en la red del clúster, con su ruta por defecto; las
rutas del laboratorio van a 10.0.0.0/14 (redes de usuarios y enlaces) y a
10.100.0.0/24. El rango de servicios del clúster se reduce a 10.96.0.0/16 para
que no se solape con la red de servidores.
