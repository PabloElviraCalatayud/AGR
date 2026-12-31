#!/usr/bin/env python3
"""
despliegue.py - Red del laboratorio 3103 con Docker (SDN).

AGR - Práctica 3, parte 2. Genera el fichero docker-compose.yml y la
configuración de cada contenedor a partir del plan de numeración, despliega la
red, configura el anfitrión como PC Profesor y comprueba la conectividad global.

  routers/<r>/frr.conf   rutas estáticas de cada router (FRR)
  routers/vtysh.conf     configuración integrada de FRR
  routers/arranque.sh    arranque de los routers: FRR + su registro a stdout
  servidor/Dockerfile    imagen del servidor web (Node.js + SSR-master-server)
  fluentd/fluent.conf    recogida de registros (de los routers y del servidor)
  logs/                  datos que guarda fluentd

Órdenes (como root):
  sudo ./despliegue.py generar       sólo genera docker-compose.yml y la configuración
  sudo ./despliegue.py crear         genera, construye, arranca y configura el anfitrión
  sudo ./despliegue.py probar        plan de pruebas de conectividad global
  sudo ./despliegue.py estado        contenedores, direcciones y rutas del anfitrión
  sudo ./despliegue.py logs          datos de FRR recogidos por fluentd
  sudo ./despliegue.py consola ra    vtysh en un router (sh en el resto)
  sudo ./despliegue.py destruir      para y borra contenedores, redes y rutas
"""

import argparse
import ipaddress
import json
import logging
import os
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

AQUI = Path(__file__).resolve().parent
COMPOSE = AQUI / "docker-compose.yml"
PROYECTO = "lab3103"

IMG_FRR = "frrouting/frr:v8.4.1"
IMG_PC = "alpine:3.20"
IMG_FLUENTD = "fluent/fluentd:v1.19-2"
IMG_SERVIDOR = "lab3103-servidor"

# --- Plan de numeración (plano del laboratorio 3103) ------------------------
# Red -> (subred, descripción, dirección del anfitrión en esa red)
# Docker reserva una dirección de cada red para el puente del anfitrión: en los
# enlaces entre routers se usa /29 en vez de /30 (mismas direcciones .1 y .2).
# El anfitrión sólo conserva su dirección en la red del PC Profesor; en las
# demás se le quita, para que llegue al laboratorio a través de RA.
REDES = {
    "srv":  ("10.100.0.0/24", "Red de servidores",       "10.100.0.254"),
    "prof": ("10.200.0.0/30", "PC Profesor (anfitrión)", "10.200.0.2"),
    "ab":   ("10.1.0.0/29",   "Enlace RA-RB",            "10.1.0.6"),
    "bc":   ("10.2.0.0/29",   "Enlace RB-RC",            "10.2.0.6"),
    "bd":   ("10.3.0.0/29",   "Enlace RB-RD",            "10.3.0.6"),
    "red1": ("10.0.1.0/24",   "RED 1",                   "10.0.1.254"),
    "red2": ("10.0.2.0/24",   "RED 2",                   "10.0.2.254"),
    "red3": ("10.0.3.0/24",   "RED 3",                   "10.0.3.254"),
    "red4": ("10.0.4.0/24",   "RED 4",                   "10.0.4.254"),
}
ANFITRION = "10.200.0.2"           # PC Profesor
PASARELA_ANFITRION = "10.200.0.1"  # RA

# Contenedor -> (rol, {red: IP}, puerta de enlace o rutas estáticas de FRR)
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
    "rc": ("router", {"bc": "10.2.0.2", "red1": "10.0.1.1", "red2": "10.0.2.1"},
           [("0.0.0.0/0", "10.2.0.1")]),
    "rd": ("router", {"bd": "10.3.0.2", "red3": "10.0.3.1", "red4": "10.0.4.1"},
           [("0.0.0.0/0", "10.3.0.1")]),
    "srv": ("servidor", {"srv": "10.100.0.11"}, "10.100.0.1"),
    "pc1": ("pc", {"red1": "10.0.1.10"}, "10.0.1.1"),
    "pc2": ("pc", {"red2": "10.0.2.10"}, "10.0.2.1"),
    "pc3": ("pc", {"red3": "10.0.3.10"}, "10.0.3.1"),
    "pc4": ("pc", {"red4": "10.0.4.10"}, "10.0.4.1"),
}
WEB = "http://10.100.0.11:3000/"
BRIDGE_NF = Path("/proc/sys/net/bridge/bridge-nf-call-iptables")
BRIDGE_NF_ORIGINAL = AQUI / ".bridge-nf-original"   # sólo con Docker 28.0 y 28.1
TODAS_LAS_IPS = [ip for _, ips, _ in CONTENEDORES.values() for ip in ips.values()] + [ANFITRION]

log = logging.getLogger("despliegue")


# --------------------------------------------------------------------------
# Utilidades
# --------------------------------------------------------------------------
def info(msg):
    """Mensajes que el programa siempre muestra (print)."""
    print(f"\033[1;36m>>>\033[0m {msg}", flush=True)


def sh(cmd, check=True, capture=False, timeout=None):
    log.debug("$ %s", " ".join(map(str, cmd)))
    r = subprocess.run([str(c) for c in cmd], text=True, capture_output=capture,
                       timeout=timeout)
    if check and r.returncode != 0:
        detalle = (r.stderr or "").strip() if capture else ""
        raise RuntimeError(f"falló: {' '.join(map(str, cmd))}\n{detalle}")
    return r


def compose(*args, check=True, capture=False):
    return sh(["docker", "compose", "-p", PROYECTO, "-f", COMPOSE, *args],
              check=check, capture=capture)


def dexec(contenedor, orden, timeout=120):
    """Orden dentro de un contenedor (docker exec)."""
    try:
        return sh(["docker", "exec", contenedor, "sh", "-c", orden],
                  check=False, capture=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess([], 124, "", "timeout")


def root():
    if os.geteuid() != 0:
        sys.exit("Ejecute como root: sudo ./despliegue.py ...")


def puente(red):
    return f"dk-{red}"     # nombre del bridge de Linux de cada red


# --------------------------------------------------------------------------
# Generación de ficheros
# --------------------------------------------------------------------------
FRR_CONF = """! /etc/frr/frr.conf de {nombre} - generado por despliegue.py
frr defaults traditional
hostname {nombre}
service integrated-vtysh-config
log file /var/log/frr/frr.log informational
log timestamp precision 3
!
{rutas}
!
line vty
!
"""

ARRANQUE = """#!/bin/sh
# arranque.sh - Arranque de un router (generado por despliegue.py).
# 1. Quita la ruta por defecto que pone Docker: la instala FRR.
# 2. Arranca FRR (watchfrr, zebra y staticd) y aplica /etc/frr/frr.conf.
# 3. Vuelca el registro de FRR a la salida estándar, de donde lo recoge el
#    logging driver de Docker y lo envía a fluentd.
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
"""

DOCKERFILE_SERVIDOR = """# Servidor web del laboratorio: SSR-master-server sobre Node.js 22
FROM node:22-alpine
RUN apk add --no-cache git
RUN git clone --depth 1 https://github.com/gisai/SSR-master-server.git /opt/ssr-master-server \\
 && cd /opt/ssr-master-server \\
 && npm install --omit=dev --no-audit --no-fund \\
 && mkdir -p public/logs
WORKDIR /opt/ssr-master-server
EXPOSE 3000
# La ruta por defecto hacia RA se pone al arrancar (variable PASARELA).
# Se lanza "node app.js": "npm start" falla con EADDRINUSE (doble listen).
CMD ["sh", "-c", "ip route replace default via $PASARELA && exec node app.js"]
"""

FLUENT_CONF = """# fluent.conf - Recogida de registros del laboratorio (generado por despliegue.py)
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
"""


def logging_fluentd(etiqueta):
    return {"driver": "fluentd",
            "options": {"fluentd-address": "127.0.0.1:24224",
                        "fluentd-async": "true",       # no esperar a fluentd
                        "tag": etiqueta}}


def generar_compose():
    """docker-compose.yml a partir del plan de numeración."""
    servicios = {
        "fluentd": {
            "image": IMG_FLUENTD,
            "container_name": "fluentd",
            "ports": ["127.0.0.1:24224:24224", "127.0.0.1:24224:24224/udp"],
            "volumes": ["./fluentd/fluent.conf:/fluentd/etc/fluent.conf:ro",
                        "./logs:/fluentd/log"],
            # sano cuando acepta conexiones: los routers no arrancan antes, para
            # que no se pierdan sus primeros registros
            "healthcheck": {"test": ["CMD", "ruby", "-rsocket", "-e",
                                     "TCPSocket.new('127.0.0.1', 24224).close"],
                            "interval": "2s", "timeout": "2s", "retries": 30},
            "restart": "unless-stopped",
        }
    }
    espera_fluentd = {"fluentd": {"condition": "service_healthy"}}
    for nombre, (rol, ips, extra) in CONTENEDORES.items():
        redes = {red: {"ipv4_address": ip} for red, ip in ips.items()}
        s = {"container_name": nombre, "hostname": nombre, "networks": redes,
             "restart": "unless-stopped"}
        if rol == "router":
            s.update({
                "image": IMG_FRR,
                "cap_add": ["NET_ADMIN", "NET_RAW", "SYS_ADMIN"],
                "sysctls": {"net.ipv4.ip_forward": 1,
                            "net.ipv4.conf.all.rp_filter": 0,
                            "net.ipv4.conf.default.rp_filter": 0},
                "volumes": [f"./routers/{nombre}/frr.conf:/etc/frr/frr.conf",
                            "./routers/vtysh.conf:/etc/frr/vtysh.conf:ro",
                            "./routers/arranque.sh:/arranque.sh:ro"],
                "entrypoint": ["/sbin/tini", "--", "/bin/sh", "/arranque.sh"],
                "depends_on": espera_fluentd,
                "logging": logging_fluentd(f"frr.{nombre}"),
            })
        elif rol == "servidor":
            s.update({
                "build": "./servidor",
                "image": IMG_SERVIDOR,
                "cap_add": ["NET_ADMIN"],
                "environment": {"PASARELA": extra},
                "depends_on": espera_fluentd,
                "logging": logging_fluentd(f"web.{nombre}"),
            })
        else:   # PC: alpine (busybox trae ip, ping, traceroute y wget)
            s.update({
                "image": IMG_PC,
                "cap_add": ["NET_ADMIN", "NET_RAW"],
                "command": ["sh", "-c",
                            f"ip route replace default via {extra} && exec sleep infinity"],
            })
        servicios[nombre] = s

    redes = {}
    for red, (subred, desc, anfitrion) in REDES.items():
        opciones = {"com.docker.network.bridge.name": puente(red)}
        if red != "prof":
            # sin dirección del anfitrión en las redes del laboratorio (Docker >= 25;
            # en versiones anteriores la quita el script tras arrancar)
            opciones["com.docker.network.bridge.inhibit_ipv4"] = "true"
        # Docker >= 28 descarta los paquetes dirigidos a un contenedor que no
        # llegan por la red de ese contenedor (reglas en la tabla raw). Aquí los
        # routers reenvían precisamente esos paquetes (p. ej. a 10.2.0.1 de RB
        # por el enlace RA-RB): se desactiva esa protección en estas redes.
        opciones["com.docker.network.bridge.gateway_mode_ipv4"] = "nat-unprotected"
        redes[red] = {"name": f"{PROYECTO}-{red}", "driver": "bridge",
                      "driver_opts": opciones,
                      "ipam": {"config": [{"subnet": subred, "gateway": anfitrion}]},
                      "labels": {"descripcion": desc}}
    return {"name": PROYECTO, "services": servicios, "networks": redes}


def cmd_generar(args=None):
    try:
        import yaml
    except ImportError:
        sys.exit("Falta PyYAML: sudo apt install python3-yaml")
    info("Generando docker-compose.yml y la configuración de los contenedores")
    for nombre, (rol, _, rutas) in CONTENEDORES.items():
        if rol == "router":
            d = AQUI / "routers" / nombre
            d.mkdir(parents=True, exist_ok=True)
            texto = "\n".join(f"ip route {dst} {gw}" for dst, gw in rutas)
            (d / "frr.conf").write_text(FRR_CONF.format(nombre=nombre.upper(), rutas=texto))
            log.info("routers/%s/frr.conf: %d rutas estáticas", nombre, len(rutas))
    (AQUI / "routers" / "vtysh.conf").write_text("service integrated-vtysh-config\n")
    arranque = AQUI / "routers" / "arranque.sh"
    arranque.write_text(ARRANQUE)
    arranque.chmod(0o755)
    (AQUI / "servidor").mkdir(exist_ok=True)
    (AQUI / "servidor" / "Dockerfile").write_text(DOCKERFILE_SERVIDOR)
    (AQUI / "fluentd").mkdir(exist_ok=True)
    (AQUI / "fluentd" / "fluent.conf").write_text(FLUENT_CONF)
    logs = AQUI / "logs"
    logs.mkdir(exist_ok=True)
    logs.chmod(0o777)            # fluentd escribe con su propio usuario
    cabecera = ("# docker-compose.yml - Laboratorio 3103 con Docker\n"
                "# Generado por despliegue.py a partir del plan de numeración: no editar a mano.\n")
    class SinAnclas(yaml.SafeDumper):           # sin &id001/*id001 en el fichero
        def ignore_aliases(self, data):
            return True
    COMPOSE.write_text(cabecera + yaml.dump(generar_compose(), Dumper=SinAnclas, sort_keys=False,
                                            allow_unicode=True, width=100))
    info(f"Generado {COMPOSE.name}: {len(CONTENEDORES) + 1} contenedores y {len(REDES)} redes")


# --------------------------------------------------------------------------
# Anfitrión (PC Profesor)
# --------------------------------------------------------------------------
def comprobar_anfitrion():
    """Las redes del laboratorio no pueden estar ya en uso en el anfitrión."""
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


# --------------------------------------------------------------------------
# Órdenes
# --------------------------------------------------------------------------
def cmd_crear(args):
    root()
    comprobar_anfitrion()
    cmd_generar()
    if args.sin_construir:
        info("Arrancando los contenedores (imagen del servidor ya construida)")
        compose("up", "-d", "--no-build", "--remove-orphans")
    else:
        info("Construyendo la imagen del servidor y arrancando los contenedores")
        compose("up", "-d", "--build", "--remove-orphans")
    configurar_anfitrion()
    esperar(args.espera)
    cmd_estado(args)
    print("\nSiguiente paso: sudo ./despliegue.py probar")


def esperar(timeout):
    info("Esperando a que los routers instalen sus rutas y el servidor responda...")
    fin = time.time() + timeout
    pendientes = set(CONTENEDORES)
    while pendientes and time.time() < fin:
        for c in sorted(pendientes):
            rol = CONTENEDORES[c][0]
            if rol == "router":     # FRR ha instalado sus rutas estáticas en el kernel
                ok = dexec(c, "ip route | grep -qE 'proto (196|static)'").returncode == 0
            elif rol == "servidor":
                ok = dexec(c, "wget -q -O /dev/null -T 3 http://127.0.0.1:3000/").returncode == 0
            else:
                ok = dexec(c, "ip route | grep -q '^default via'").returncode == 0
            if ok:
                log.info("%s listo", c)
                pendientes.discard(c)
        if pendientes:
            time.sleep(2)
    if pendientes:
        log.warning("No están listos tras %ss: %s", timeout, " ".join(sorted(pendientes)))


def cmd_estado(args):
    print(f"\n{'CONTENEDOR':<11} {'ESTADO':<10} {'ROL':<9} DIRECCIONES")
    for c, (rol, ips, _) in CONTENEDORES.items():
        r = sh(["docker", "inspect", "-f", "{{.State.Status}}", c], check=False, capture=True)
        estado = r.stdout.strip() if r.returncode == 0 else "no existe"
        direcciones = "  ".join(f"{red}:{ip}" for red, ip in ips.items())
        print(f"{c:<11} {estado:<10} {rol:<9} {direcciones}")
    r = sh(["docker", "inspect", "-f", "{{.State.Status}}", "fluentd"], check=False, capture=True)
    print(f"{'fluentd':<11} {r.stdout.strip() or 'no existe':<10} {'logs':<9} 127.0.0.1:24224")


def cmd_consola(args):
    rol = CONTENEDORES.get(args.contenedor, ("",))[0]
    orden = ["vtysh"] if rol == "router" else ["sh"]
    os.execvp("docker", ["docker", "exec", "-it", args.contenedor, *orden])


def cmd_logs(args):
    root()
    ficheros = sorted((AQUI / "logs").glob("frr/*.log"))
    if not ficheros:
        print("Todavía no hay datos de FRR en logs/frr/ (fluentd escribe cada 5 s)")
        return 1
    for f in ficheros:
        lineas = f.read_text(errors="replace").splitlines()
        print(f"\n== {f.relative_to(AQUI)}: {len(lineas)} registros; últimos {args.n}:")
        for linea in lineas[-args.n:]:
            # formato de fluentd: hora <TAB> etiqueta <TAB> registro JSON
            hora, etiqueta, registro = (linea.split("\t", 2) + ["", ""])[:3]
            try:
                mensaje = json.loads(registro).get("log", registro)
            except ValueError:
                mensaje = registro
            print(f"  {etiqueta}  {mensaje}")


def prueba_contenedor():
    """Orden de cada contenedor: ping a todas las IPs y acceso web (busybox)."""
    return ("ok=0; fail=''; for ip in " + " ".join(TODAS_LAS_IPS) + "; do "
            "if ping -c1 -W1 $ip >/dev/null 2>&1; then ok=$((ok+1)); "
            "else fail=\"$fail $ip\"; fi; done; "
            "if wget -q -O /dev/null -T 5 " + WEB + "; then web=200; else web=ERR; fi; "
            "echo \"$ok $web$fail\"")


def cmd_probar(args):
    root()
    resultados, informe = [], []

    def anotar(origen, prueba, ok, detalle=""):
        resultados.append(ok)
        marca = "\033[32mOK   \033[0m" if ok else "\033[31mFALLO\033[0m"
        print(f"  {marca} {origen:<9} {prueba}")
        informe.append(f"[{'OK' if ok else 'FALLO'}] {origen:<9} {prueba}")
        if detalle:
            informe.extend("      " + l for l in detalle.strip().splitlines())

    print("\n1) Anfitrión (PC Profesor) -> todas las IPs del laboratorio y servidor web")
    for c, (_, ips, _) in CONTENEDORES.items():
        for ip in ips.values():
            ok = sh(["ping", "-c", "2", "-W", "2", ip], check=False, capture=True).returncode == 0
            anotar("anfitrion", f"ping {ip:<12} ({c})", ok)
    r = sh(["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}", "--max-time", "10", WEB],
           check=False, capture=True)
    anotar("anfitrion", f"HTTP GET {WEB} -> {r.stdout}", r.stdout == "200")
    r = sh(["curl", "-s", "--max-time", "10",
            WEB + "record?id_nodo=docker&temperatura=21&humedad=40&co2=400&volatiles=10"],
           check=False, capture=True)
    anotar("anfitrion", "HTTP GET /record (escritura de datos)", "Saving" in r.stdout)

    print("\n2) Caminos desde el anfitrión (traceroute a cada PC)")
    for c in ("pc1", "pc2", "pc3", "pc4"):
        ip = next(iter(CONTENEDORES[c][1].values()))
        r = sh(["traceroute", "-n", "-w", "2", "-q", "1", ip], check=False, capture=True)
        lineas = r.stdout.strip().splitlines()
        anotar("anfitrion", f"traceroute {ip}", bool(lineas) and ip in lineas[-1], r.stdout)

    print(f"\n3) Desde cada contenedor: ping a las {len(TODAS_LAS_IPS)} IPs y acceso web")
    for c in CONTENEDORES:
        r = dexec(c, prueba_contenedor())
        if r.returncode != 0 or not r.stdout.strip():
            anotar(c, "conectividad global (sin respuesta)", False, r.stderr)
            continue
        ok, web, *fallan = r.stdout.split()
        anotar(c, f"{ok}/{len(TODAS_LAS_IPS)} IPs, web={web}"
               + (f", fallan: {' '.join(fallan)}" if fallan else ""),
               ok == str(len(TODAS_LAS_IPS)) and web == "200")

    print("\n4) Destino de fuera del laboratorio: sin bucle de encaminamiento")
    r = dexec("pc1", "traceroute -n -w 1 -q 1 -m 6 8.8.8.8")
    saltos = [l.split()[1] for l in r.stdout.splitlines()[1:] if len(l.split()) > 1]
    anotar("pc1", "traceroute 8.8.8.8: RA responde 'red inalcanzable' (sin bucle)",
           "10.1.0.1" in saltos and saltos.count("10.1.0.1") == 1, r.stdout)

    print("\n5) Tablas de rutas de los routers (FRR)")
    for c, (rol, _, _) in CONTENEDORES.items():
        if rol == "router":
            r = dexec(c, "vtysh -c 'show ip route' | grep -E '^[CS]'")
            anotar(c, "show ip route", r.returncode == 0 and "S>*" in r.stdout, r.stdout)

    print("\n6) fluentd: datos de FRR guardados en logs/frr/")
    time.sleep(6)                                  # fluentd escribe cada 5 s
    for c, (rol, _, _) in CONTENEDORES.items():
        if rol == "router":
            ficheros = list((AQUI / "logs" / "frr").glob(f"{c}.*.log"))
            n = sum(len(f.read_text(errors="replace").splitlines()) for f in ficheros)
            anotar(c, f"logs/frr/{c}.*.log: {n} registros", n > 0)

    total, ok = len(resultados), sum(resultados)
    print(f"\nResultado: {ok}/{total} pruebas correctas")
    if args.informe:
        Path(args.informe).write_text(
            f"Plan de pruebas (Docker) - {datetime.now():%Y-%m-%d %H:%M:%S}\n"
            f"Resultado: {ok}/{total} pruebas correctas\n\n" + "\n".join(informe) + "\n")
        print(f"Informe guardado en {args.informe}")
    return 0 if ok == total else 1


def cmd_destruir(args):
    root()
    if COMPOSE.exists():
        info("Parando y borrando contenedores y redes")
        compose("down", "-v", "--remove-orphans", check=False)
    limpiar_anfitrion()
    print("Hecho. Los datos de fluentd se conservan en logs/")


# --------------------------------------------------------------------------
def main():
    p = argparse.ArgumentParser(description="Laboratorio 3103 con Docker (AGR)",
                                formatter_class=argparse.RawDescriptionHelpFormatter,
                                epilog=__doc__)
    p.add_argument("-v", "--verbose", action="store_true", help="trazas de depuración")
    sub = p.add_subparsers(dest="orden", required=True)
    sub.add_parser("generar", help="genera docker-compose.yml y la configuración").set_defaults(func=cmd_generar)
    s = sub.add_parser("crear", help="genera, construye y arranca la red")
    s.add_argument("--espera", type=int, default=120, help="segundos de espera al arranque")
    s.add_argument("--sin-construir", action="store_true",
                   help="no reconstruye la imagen del servidor (usa la ya construida)")
    s.set_defaults(func=cmd_crear)
    s = sub.add_parser("probar", help="plan de pruebas de conectividad global")
    s.add_argument("--informe", help="guarda el resultado en este fichero")
    s.set_defaults(func=cmd_probar)
    sub.add_parser("estado", help="estado de los contenedores").set_defaults(func=cmd_estado)
    s = sub.add_parser("logs", help="datos de FRR recogidos por fluentd")
    s.add_argument("-n", type=int, default=5, help="registros a mostrar por router")
    s.set_defaults(func=cmd_logs)
    s = sub.add_parser("consola", help="vtysh (routers) o sh en un contenedor")
    s.add_argument("contenedor", choices=list(CONTENEDORES))
    s.set_defaults(func=cmd_consola)
    sub.add_parser("destruir", help="borra contenedores, redes y rutas").set_defaults(func=cmd_destruir)

    args = p.parse_args()
    logging.basicConfig(level=logging.DEBUG if args.verbose else logging.INFO,
                        format="%(levelname)s: %(message)s")
    try:
        sys.exit(args.func(args) or 0)
    except (RuntimeError, subprocess.TimeoutExpired) as e:
        log.error("%s", e)
        sys.exit(1)


if __name__ == "__main__":
    main()
