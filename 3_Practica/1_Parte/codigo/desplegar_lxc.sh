#!/bin/bash
# desplegar_lxc.sh - Servidor web Node.js (SSR-master-server) en contenedores LXC.
#
# AGR - Práctica 3, parte 1. Crea uno o varios contenedores Ubuntu 22.04 con
# LXC, instala en ellos Node.js 22, descarga el servidor de GitHub y lo deja
# como servicio systemd en el puerto 3000, accesible desde el anfitrión.
# Con varias instancias, un contenedor "lb" con nginx reparte las peticiones.
# Los contenedores arrancan solos con el PC y el anfitrión queda preparado para
# llegar a ellos también después de reiniciar.
#
# Uso (como root):
#   sudo ./desplegar_lxc.sh crear [-n N]   N instancias web1..webN (por defecto 1)
#                                         y, si N > 1, el balanceador lb
#   sudo ./desplegar_lxc.sh probar         acceso web desde el anfitrión
#   sudo ./desplegar_lxc.sh estado         contenedores y direcciones
#   sudo ./desplegar_lxc.sh destruir       para y borra los contenedores
set -euo pipefail

REPO="https://github.com/gisai/SSR-master-server.git"
DISTRO=(--dist ubuntu --release jammy --arch amd64)
PUERTO=3000

info() { echo -e "\033[1;36m>>>\033[0m $*"; }
error() { echo -e "\033[1;31mERROR:\033[0m $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || error "ejecute como root: sudo $0 $*"

instancias() { lxc-ls -1 2>/dev/null | grep -E '^web[0-9]+$' | sort -V || true; }
ip_de() { lxc-info -n "$1" -iH 2>/dev/null | grep -m1 -E '^[0-9]+\.' || true; }
dentro() { local c=$1; shift; lxc-attach -n "$c" --clear-env -- env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"; }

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

instalar_web() {
    local c=$1
    info "$c: instalando Node.js 22 y SSR-master-server"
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
        # app.js ya escucha en el 3000; npm start (bin/www) falla con EADDRINUSE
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
        systemctl daemon-reload && systemctl enable --now ssr-server
        systemctl restart ssr-server"
}

crear_balanceador() {
    local servidores=""
    for c in $(instancias); do servidores+="        server $(ip_de "$c"):$PUERTO;"$'\n'; done
    crear_contenedor lb
    info "lb: nginx repartiendo las peticiones entre $(instancias | tr '\n' ' ')"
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

esperar_web() {
    local url=$1
    for _ in $(seq 1 30); do
        curl -fs -o /dev/null --max-time 3 "$url" && return 0
        sleep 2
    done
    return 1
}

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
    echo; echo "Siguiente paso: sudo $0 probar"
}

cmd_estado() {
    echo; lxc-ls -f
    echo
    for c in $(instancias); do echo "  $c: http://$(ip_de "$c"):$PUERTO/"; done
    lxc-info -n lb >/dev/null 2>&1 && echo "  lb (balanceador): http://$(ip_de lb)/"
    return 0
}

cmd_probar() {
    local ok=0 total=0
    probar() {   # descripción, orden
        total=$((total + 1))
        if eval "$2" >/dev/null 2>&1; then ok=$((ok + 1)); echo -e "  \033[32mOK\033[0m    $1"
        else echo -e "  \033[31mFALLO\033[0m $1"; fi
    }
    probar "anfitrión: ruta $LXC_NETWORK por $LXC_BRIDGE" \
        "ip route show $LXC_NETWORK | grep -q 'dev $LXC_BRIDGE'"
    for c in $(instancias); do
        local ip; ip=$(ip_de "$c")
        probar "$c: arranque automático con el PC" "grep -q '^lxc.start.auto = 1' /var/lib/lxc/$c/config"
        probar "$c: servicio ssr-server activo" "dentro $c systemctl is-active --quiet ssr-server"
        probar "$c: puerto $PUERTO dentro del contenedor" "dentro $c curl -fs -o /dev/null http://localhost:$PUERTO/"
        probar "anfitrión -> $c (http://$ip:$PUERTO/)" "curl -fs -o /dev/null --max-time 5 http://$ip:$PUERTO/"
        probar "anfitrión -> $c: /record (escritura de datos)" \
            "curl -fs --max-time 5 'http://$ip:$PUERTO/record?id_nodo=$c&temperatura=21&humedad=40&co2=400&volatiles=10' | grep -q Saving"
    done
    if lxc-info -n lb >/dev/null 2>&1; then
        local lb; lb=$(ip_de lb)
        probar "anfitrión -> lb (http://$lb/)" "curl -fs -o /dev/null --max-time 5 http://$lb/"
        echo "  Reparto de 6 peticiones al balanceador (cabecera X-Instancia):"
        for _ in $(seq 1 6); do
            curl -s -D - -o /dev/null --max-time 5 "http://$lb/" | grep -i '^x-instancia' | sed 's/^/    /'
        done
    fi
    echo; echo "Resultado: $ok/$total pruebas correctas"
    [ "$ok" -eq "$total" ]
}

cmd_destruir() {
    for c in $(instancias) lb; do
        lxc-info -n "$c" >/dev/null 2>&1 || continue
        lxc-stop -n "$c" -k 2>/dev/null || true
        lxc-destroy -n "$c" && echo "$c: eliminado"
    done
    if [ -f "$UNIDAD_CORTAFUEGOS" ]; then
        systemctl disable --now -q lxc-docker-user.service
        rm -f "$UNIDAD_CORTAFUEGOS" && systemctl daemon-reload
        for sentido in -i -o; do
            iptables -D DOCKER-USER "$sentido" "$LXC_BRIDGE" -j ACCEPT 2>/dev/null || true
        done
        echo "Reglas de $LXC_BRIDGE en el cortafuegos de Docker: eliminadas"
    fi
}

case "${1:-}" in
    crear)    shift; cmd_crear "$@" ;;
    probar)   cmd_probar ;;
    estado)   cmd_estado ;;
    destruir) cmd_destruir ;;
    *) sed -n '2,16p' "$0"; exit 1 ;;
esac
