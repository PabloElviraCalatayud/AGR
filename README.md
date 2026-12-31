# AGR – Administración y Gestión de Redes

Prácticas del curso 2026-2027. Cada práctica tiene su carpeta y, dentro, una
carpeta por parte con el código y la documentación de esa parte. Los
documentos de toda la práctica (memoria, enunciado, guías) están en la
carpeta `documentacion/` de la práctica.

```
AGR/
├── 2_Practica/                 Virtualización
│   ├── documentacion/          memoria, enunciado, guía, manual y diagramas
│   ├── 1_Parte/                Vagrant + VirtualBox
│   │   ├── codigo/
│   │   └── documentacion/
│   └── 2_Parte/                red del laboratorio 3103 con QEMU-KVM
│       ├── codigo/
│       └── documentacion/
├── 3_Practica/                 Contenedores
│   ├── documentacion/          memoria, enunciado, explicación detallada y guía paso a paso
│   ├── 1_Parte/                LXC
│   │   ├── codigo/
│   │   └── documentacion/
│   ├── 2_Parte/                red del laboratorio 3103 con Docker
│   │   ├── codigo/
│   │   └── documentacion/
│   └── 3_Parte/                Kubernetes
│       ├── codigo/
│       └── documentacion/
└── 4_Practica/                 Migración de la red del laboratorio 3103 a Kubernetes (Multus)
    ├── codigo/                 manifiestos y despliegue.sh
    └── documentacion/          memoria, enunciado y capturas
```

Cada práctica tiene su propio `README.md` con las órdenes de cada parte. La
práctica 4 tiene una sola parte: su código y su documentación están directamente
en `4_Practica/`.
