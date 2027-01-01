#!/bin/bash
# despliegue.sh - Red del laboratorio 3103 en Kubernetes con Multus (práctica 4).
#
# AGR - Práctica 4. Migra a Kubernetes la red de la práctica 3 (Docker): cuatro
# routers FRR, un servidor web y un PC en cada red de usuarios. Cada red es una
# NetworkAttachmentDefinition (NAD) de Multus; los manifiestos están en
# manifiestos/ y la monitorización (Prometheus y Grafana) en
# manifiestos/monitorizacion/.
#
#   ./despliegue.sh preparar         arranca minikube (perfil p4) e instala Multus
#   ./despliegue.sh crear            crea las redes y los pods del laboratorio
#   ./despliegue.sh probar [-i F]    plan de validación (con -i guarda el informe en F)
#   ./despliegue.sh estado           pods, nodos donde están y direcciones
#   ./despliegue.sh consola <pod>    vtysh en un router, sh en el resto
#   ./despliegue.sh enlace <router> <interfaz> down|up   simula la caída de un enlace
#   ./despliegue.sh monitorizacion   sonda, Prometheus y Grafana (http://localhost:3001)
#   ./despliegue.sh destruir         borra el laboratorio (el espacio de nombres)
#   ./despliegue.sh borrar-cluster   borra el clúster de minikube
set -uo pipefail
cd "$(dirname "$0")" || exit 1

PERFIL=${PERFIL:-p4}              # perfil de minikube (no toca el de la práctica 3)
NS=lab3103
CNI_VERSION=v1.9.1                # plugins CNI de referencia (bridge y static)
export MINIKUBE_IN_STYLE=false    # minikube sin emojis

k() { kubectl --context "$PERFIL" -n "$NS" "$@"; }
kx() { local pod=$1 cont=$2; shift 2; k exec "$pod" -c "$cont" -- "$@"; }
info() { echo -e "\033[1;36m>>>\033[0m $*"; }
error() { echo -e "\033[1;31mERROR:\033[0m $*" >&2; exit 1; }

ROUTERS="ra rb rc rd"
PCS="pc1 pc2 pc3 pc4"
WEB=http://10.100.0.11:3000/
# pod -> "interfaz=dirección ..." (plan de numeración)
declare -A IPS=(
    [ra]="srv=10.100.0.1 ab=10.1.0.1"
    [rb]="ab=10.1.0.2 bc=10.2.0.1 bd=10.3.0.1"
    [rc]="bc=10.2.0.2 red1=10.0.1.1 red2=10.0.2.1"
    [rd]="bd=10.3.0.2 red3=10.0.3.1 red4=10.0.4.1"
    [srv]="srv=10.100.0.11"
    [pc1]="red1=10.0.1.10" [pc2]="red2=10.0.2.10" [pc3]="red3=10.0.3.10" [pc4]="red4=10.0.4.10"
)
TODAS=$(for p in $ROUTERS srv $PCS; do for par in ${IPS[$p]}; do echo -n "${par#*=} "; done; done)
contenedor() { case $1 in r?) echo frr ;; srv) echo web ;; *) echo pc ;; esac; }

# Los puentes de las NAD (lab-*) están en el nodo de minikube. Con br_netfilter
# activo (bridge-nf-call-iptables = 1, como lo deja minikube al arrancar), los
# paquetes IP que cruzan un puente pasan por el cortafuegos del nodo (reglas de
# kube-proxy, kindnet y Docker), que los descarta: ni dos vecinos de un enlace se
# ven, aunque la resolución ARP sí funciona. kindnet no usa puentes (encamina cada pod por su
# veth), así que basta con que los puentes no pasen por el cortafuegos. Se aplica
# antes de crear y de probar porque no sobrevive a un reinicio del nodo.
permitir_puentes() {
    minikube -p "$PERFIL" ssh -- "echo 0 | sudo tee /proc/sys/net/bridge/bridge-nf-call-iptables >/dev/null" ||
        error "no se ha podido cambiar bridge-nf-call-iptables en el nodo"
}

# ---------------------------------------------------------------------------
preparar() {
    command -v kubectl >/dev/null || error "falta kubectl (vea documentacion/entregables/como_ejecutar.txt)"
    command -v minikube >/dev/null || error "falta minikube (vea documentacion/entregables/como_ejecutar.txt)"
    docker version >/dev/null 2>&1 || error "su usuario no puede usar Docker (minikube lo necesita):
    sudo usermod -aG docker \$USER && newgrp docker"
    # La red de servidores 10.100.0.0/24 está dentro del rango de servicios por
    # defecto de Kubernetes (10.96.0.0/12): se reduce a 10.96.0.0/16.
    # containerd como motor de contenedores del nodo: es la combinación con la que
    # se prueba Multus (kind); kindnet es la red principal del clúster (eth0).
    info "Arrancando minikube (perfil $PERFIL): containerd y kindnet"
    minikube start -p "$PERFIL" --driver=docker --container-runtime=containerd --cni=kindnet \
        --service-cluster-ip-range=10.96.0.0/16 --memory=4g || error "minikube no ha arrancado"
    info "Plugins CNI de referencia $CNI_VERSION (bridge y static) en el nodo"
    local tgz=/tmp/cni-plugins-$CNI_VERSION.tgz
    [ -s "$tgz" ] || curl -fsSL -o "$tgz" \
        "https://github.com/containernetworking/plugins/releases/download/$CNI_VERSION/cni-plugins-linux-amd64-$CNI_VERSION.tgz" ||
        error "no se han podido descargar los plugins CNI"
    minikube -p "$PERFIL" cp "$tgz" "$PERFIL:/tmp/cni-plugins.tgz" >/dev/null
    minikube -p "$PERFIL" ssh -- sudo tar -xzf /tmp/cni-plugins.tgz -C /opt/cni/bin ./bridge ./static
    info "Puentes lab-* del nodo fuera del cortafuegos (bridge-nf-call-iptables = 0)"
    permitir_puentes
    info "Multus (manifiestos/00-multus.yaml)"
    kubectl --context "$PERFIL" apply -f manifiestos/00-multus.yaml
    kubectl --context "$PERFIL" -n kube-system rollout status daemonset/kube-multus-ds --timeout=300s ||
        error "Multus no ha arrancado"
    kubectl --context "$PERFIL" get nodes -o wide
}

crear() {
    kubectl --context "$PERFIL" get crd network-attachment-definitions.k8s.cni.cncf.io >/dev/null 2>&1 ||
        error "Multus no está instalado: ejecute antes ./despliegue.sh preparar"
    permitir_puentes
    info "Redes (NAD) y pods del laboratorio"
    kubectl --context "$PERFIL" apply -f manifiestos/01-namespace.yaml
    k apply -f manifiestos/02-redes.yaml -f manifiestos/03-routers.yaml \
        -f manifiestos/04-servidor.yaml -f manifiestos/05-pcs.yaml
    info "Esperando a que los pods estén listos (la primera vez se descargan las imágenes)..."
    k wait --for=condition=Ready pod -l app=lab3103 --timeout=600s ||
        { k get pods; error "hay pods que no están listos (k describe pod <pod>)"; }
    estado
    echo; echo "Siguiente paso: ./despliegue.sh probar"
}

estado() {
    echo; k get pods -o wide
    echo; echo "Redes de Multus de cada pod (anotación network-status):"
    for p in $ROUTERS srv $PCS; do
        k get pod "$p" -o jsonpath='{.metadata.annotations.k8s\.v1\.cni\.cncf\.io/network-status}' 2>/dev/null |
            python3 -c "import json,sys
redes = [r for r in json.load(sys.stdin) if r.get('interface') != 'eth0']
print('  %-4s ' % '$p' + '  '.join('%s:%s' % (r['interface'], r['ips'][0]) for r in redes))" 2>/dev/null ||
            echo "  $p   (no existe)"
    done
}

consola() {
    local pod=${1:?indique un pod: ra rb rc rd srv pc1 pc2 pc3 pc4}
    case $pod in
        r?) k exec -it "$pod" -c frr -- vtysh ;;
        *) k exec -it "$pod" -c "$(contenedor "$pod")" -- sh ;;
    esac
}

enlace() {
    local router=${1:-} interfaz=${2:-} estado=${3:-}
    [[ $router == r? && -n $interfaz && $estado =~ ^(up|down)$ ]] ||
        error "uso: ./despliegue.sh enlace <router> <interfaz> down|up   (ej.: enlace rb bd down)"
    kx "$router" frr ip link set "$interfaz" "$estado" || error "no se ha podido cambiar $router/$interfaz"
    info "$router: interfaz $interfaz $estado. Tabla de rutas:"
    kx "$router" frr vtysh -c 'show ip route'
}

# ---------------------------------------------------------------------------
probar() {
    local informe="" ok=0 total=0 salida
    [ "${1:-}" = "-i" ] && informe=${2:?falta el fichero del informe}
    local tmp; tmp=$(mktemp)
    permitir_puentes
    anotar() {   # resultado (0 = bien), origen, descripción, [detalle]
        total=$((total + 1))
        if [ "$1" -eq 0 ]; then ok=$((ok + 1)); echo -e "  \033[32mOK   \033[0m $2  $3"; echo "[OK]    $2  $3" >> "$tmp"
        else echo -e "  \033[31mFALLO\033[0m $2  $3"; echo "[FALLO] $2  $3" >> "$tmp"; fi
        [ -n "${4:-}" ] && sed 's/^/        /' <<< "$4" >> "$tmp"
        return 0
    }

    echo; echo "1) Interfaces de Multus: nombre y dirección de cada pod (plan de numeración)"
    for p in $ROUTERS srv $PCS; do
        for par in ${IPS[$p]}; do
            salida=$(kx "$p" "$(contenedor "$p")" ip -4 -o addr show dev "${par%%=*}" 2>&1)
            grep -q " ${par#*=}/" <<< "$salida"; anotar $? "$p" "interfaz ${par%%=*} con ${par#*=}" "$salida"
        done
    done

    echo; echo "2) Conectividad global: ping desde cada pod a las 16 direcciones del laboratorio"
    for p in $ROUTERS srv $PCS; do
        salida=$(kx "$p" "$(contenedor "$p")" sh -c "for ip in $TODAS; do
            ping -c1 -W2 \$ip >/dev/null 2>&1 && echo \"ok \$ip\" || echo \"FALLA \$ip\"; done" 2>&1)
        local n; n=$(grep -c '^ok' <<< "$salida")
        [ "$n" -eq 16 ]; anotar $? "$p" "$n/16 direcciones responden$(grep FALLA <<< "$salida" | tr '\n' ' ' | sed 's/FALLA/,/g')" "$salida"
    done

    echo; echo "3) Servicio web desde los PC (curl)"
    for p in $PCS; do
        salida=$(kx "$p" pc curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$WEB" 2>&1)
        [ "$salida" = 200 ]; anotar $? "$p" "curl $WEB -> HTTP $salida"
    done
    salida=$(kx pc1 pc curl -s --max-time 10 "${WEB}record?id_nodo=k8s&temperatura=21&humedad=40&co2=400&volatiles=10" 2>&1)
    grep -q Saving <<< "$salida"; anotar $? pc1 "curl /record: el servidor guarda los datos" "$salida"

    echo; echo "4) Caminos: traceroute desde cada PC al servidor"
    for p in $PCS; do
        local n=${p#pc} enlace; [ "$n" -le 2 ] && enlace=10.2.0.1 || enlace=10.3.0.1
        local esperado="10.0.$n.1 $enlace 10.1.0.1 10.100.0.11"
        salida=$(kx "$p" pc traceroute -n -w 2 -q 1 10.100.0.11 2>&1)
        local camino; camino=$(awk 'NR>1 {print $2}' <<< "$salida" | tr '\n' ' ' | sed 's/ $//')
        [ "$camino" = "$esperado" ]; anotar $? "$p" "traceroute 10.100.0.11: $camino" "$salida"
    done

    echo; echo "5) Destino inexistente del laboratorio: RB responde 'red inalcanzable' (sin bucles)"
    salida=$(kx pc1 pc traceroute -n -w 2 -q 1 -m 6 10.0.5.10 2>&1)
    grep -qE '10.2.0.1 .*!(H|N)' <<< "$(tail -1 <<< "$salida")"; anotar $? pc1 "traceroute 10.0.5.10 termina en RB (!H, inalcanzable)" "$salida"

    echo; echo "6) VLAN: RED 1 y RED 2 comparten switch pero no se ven a nivel 2"
    kx pc1 pc ip addr add 10.0.2.99/24 dev red1 2>/dev/null
    salida=$(kx pc1 pc ping -c 2 -W 1 10.0.2.10 2>&1)
    local r=$?
    kx pc1 pc ip addr del 10.0.2.99/24 dev red1 2>/dev/null
    [ $r -ne 0 ]; anotar $? pc1 "con una dirección de RED 2 en su puerto no llega a pc2 (otra VLAN)" "$salida"

    echo; echo "7) Tráfico en el enlace RB-RD (tcpdump en RB mientras pc3 hace ping al servidor)"
    k exec rb -c herramientas -- timeout 10 tcpdump -lni bd -c 4 'icmp and host 10.0.3.10 and host 10.100.0.11' > /tmp/tcpdump_rb.$$ 2>&1 &
    local captura=$!
    sleep 2; kx pc3 pc ping -c 2 -W 2 10.100.0.11 >/dev/null 2>&1; wait $captura
    salida=$(cat /tmp/tcpdump_rb.$$); rm -f /tmp/tcpdump_rb.$$
    grep -q '10.0.3.10 > 10.100.0.11' <<< "$salida" && grep -q '10.100.0.11 > 10.0.3.10' <<< "$salida"
    anotar $? rb "tcpdump en bd: petición y respuesta entre pc3 y el servidor" "$salida"

    echo; echo "8) Tablas de rutas de los routers (FRR)"
    for p in $ROUTERS; do
        local esperadas; case $p in ra) esperadas=1 ;; rb) esperadas=6 ;; *) esperadas=2 ;; esac
        salida=$(kx "$p" frr vtysh -c 'show ip route static' 2>&1)
        local n; n=$(grep -c '^S>\*' <<< "$salida")
        [ "$n" -eq "$esperadas" ]; anotar $? "$p" "show ip route static: $n rutas instaladas (S>*)" "$salida"
    done

    echo; echo "9) Registro de FRR (kubectl logs)"
    for p in $ROUTERS; do
        salida=$(k logs "$p" -c frr 2>&1 | grep -c 'all daemons up')
        [ "${salida:-0}" -ge 1 ]; anotar $? "$p" "kubectl logs $p -c frr: FRR en marcha"
    done

    echo; echo "10) Acceso desde el anfitrión (kubectl port-forward al servidor)"
    k port-forward pod/srv 18080:3000 >/dev/null 2>&1 &
    local pf=$!
    sleep 3
    salida=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:18080/ 2>&1)
    kill $pf 2>/dev/null; wait $pf 2>/dev/null
    [ "$salida" = 200 ]; anotar $? anfitrion "http://localhost:18080/ (port-forward a srv:3000) -> HTTP $salida"

    if k get deployment prometheus >/dev/null 2>&1; then
        echo; echo "11) Monitorización: Prometheus recoge las sondas de la red"
        k port-forward svc/prometheus 19090:9090 >/dev/null 2>&1 &
        pf=$!
        sleep 3
        salida=$(curl -s --max-time 5 'http://localhost:19090/api/v1/query?query=sum(probe_success)' |
            python3 -c "import json,sys; print(int(float(json.load(sys.stdin)['data']['result'][0]['value'][1])))" 2>/dev/null)
        kill $pf 2>/dev/null; wait $pf 2>/dev/null
        [ "${salida:-0}" -eq 17 ]; anotar $? prometheus "sondas correctas: ${salida:-?}/17 (16 ping + 1 web)"
    fi

    echo; echo "Resultado: $ok/$total pruebas correctas"
    if [ -n "$informe" ]; then
        { echo "Plan de validación (Kubernetes + Multus) - $(date '+%Y-%m-%d %H:%M:%S')"
          echo "Resultado: $ok/$total pruebas correctas"; echo; cat "$tmp"; } > "$informe"
        echo "Informe guardado en $informe"
    fi
    rm -f "$tmp"
    [ "$ok" -eq "$total" ]
}

monitorizacion() {
    k get pod srv >/dev/null 2>&1 || error "el laboratorio no está creado: ./despliegue.sh crear"
    info "Sonda (blackbox exporter en RED 1), Prometheus y Grafana"
    k apply -f manifiestos/monitorizacion/
    k rollout status deployment/prometheus --timeout=300s
    k rollout status deployment/grafana --timeout=300s
    k wait --for=condition=Ready pod/sonda --timeout=300s
    echo
    echo "Grafana:    http://localhost:3001  (panel \"Laboratorio 3103\")"
    echo "Prometheus: kubectl --context $PERFIL -n $NS port-forward svc/prometheus 9090:9090"
    echo "Ctrl+C para terminar"
    k port-forward svc/grafana 3001:3000
}

destruir() {
    info "Borrando el espacio de nombres $NS (pods, redes y monitorización)"
    kubectl --context "$PERFIL" delete namespace "$NS" --ignore-not-found --wait=true
}

case "${1:-}" in
    preparar) preparar ;;
    crear) crear ;;
    probar) shift; probar "$@" ;;
    estado) estado ;;
    consola) consola "${2:-}" ;;
    enlace) shift; enlace "$@" ;;
    monitorizacion) monitorizacion ;;
    destruir) destruir ;;
    borrar-cluster) minikube delete -p "$PERFIL" ;;
    *) sed -n '2,18p' "$0"; exit 1 ;;
esac
