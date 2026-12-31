#!/bin/bash
# actividades.sh - Actividades de Kubernetes de la práctica 3 (parte 3).
#
# Ejecuta, paso a paso, las cinco actividades del enunciado en un clúster local
# (minikube), mostrando cada orden antes de ejecutarla. Los manifiestos YAML
# están en manifiestos/.
#
#   ./actividades.sh preparar     instala kubectl y minikube si faltan y arranca el clúster
#   ./actividades.sh 1 ... 5      una actividad
#   ./actividades.sh todas        las cinco seguidas
#   ./actividades.sh limpiar      borra los objetos creados
#
# Con PAUSA=1 se detiene tras cada paso (para hacer las capturas).
set -uo pipefail
cd "$(dirname "$0")/manifiestos" || exit 1
export MINIKUBE_IN_STYLE=false       # minikube sin emojis

ejecutar() { printf '\n\033[1;32m$ %s\033[0m\n' "$*"; "$@"; }
pausa() { [ -n "${PAUSA:-}" ] && read -rp "   (Intro para seguir) " _; return 0; }
titulo() { echo -e "\n\033[1;36m===== $* =====\033[0m"; }
pods_listos() { kubectl wait --for=condition=Ready pod -l "$1" --timeout=180s >/dev/null; }
error() { echo -e "\033[1;31mERROR:\033[0m $*" >&2; exit 1; }

comprobar_cluster() {
    kubectl get nodes >/dev/null 2>&1 ||
        error "no hay clúster de Kubernetes accesible: ejecute antes ./actividades.sh preparar"
    # recién creado el clúster, el nodo tarda en estar listo y la cuenta de
    # servicio "default" (necesaria para crear pods) en existir
    kubectl wait --for=condition=Ready node --all --timeout=300s >/dev/null
    for _ in $(seq 1 60); do
        kubectl get serviceaccount default >/dev/null 2>&1 && return 0
        sleep 2
    done
    error "no existe la cuenta de servicio default"
}

preparar() {
    if ! command -v kubectl >/dev/null; then
        curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
        sudo install /tmp/kubectl /usr/local/bin/kubectl
    fi
    if ! command -v minikube >/dev/null; then
        curl -fsSLo /tmp/minikube https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
        sudo install /tmp/minikube /usr/local/bin/minikube
    fi
    local extra=()
    [ "$(id -u)" -eq 0 ] && extra=(--force)       # el driver docker no quiere root
    if [ "$(id -u)" -ne 0 ] && ! docker version >/dev/null 2>&1; then
        error "su usuario no puede usar Docker (minikube lo necesita). Ejecute:
    sudo usermod -aG docker \$USER && newgrp docker
y vuelva a lanzar ./actividades.sh preparar en esa misma terminal"
    fi
    ejecutar minikube start --driver=docker "${extra[@]}" || error "minikube no ha arrancado"
    comprobar_cluster
    ejecutar kubectl get nodes
}

actividad1() {
    titulo "1. Pod nginx (alpine) desde la línea de comandos y port forwarding"
    ejecutar kubectl run nginx-pod --image=nginx:alpine --port=80
    ejecutar kubectl wait --for=condition=Ready pod/nginx-pod --timeout=180s
    ejecutar kubectl get pod nginx-pod -o wide
    echo -e "\n\033[1;32m\$ kubectl port-forward pod/nginx-pod 8080:80 &\033[0m"
    kubectl port-forward pod/nginx-pod 8080:80 >/dev/null 2>&1 &
    local pf=$!
    sleep 3
    echo -e "\n\033[1;32m\$ curl -s http://localhost:8080 | grep -i title\033[0m"
    curl -s http://localhost:8080 | grep -i title
    echo "   Abra http://localhost:8080 en el navegador para verlo"
    pausa
    kill "$pf" 2>/dev/null
}

actividad2() {
    titulo "2. Pod con la etiqueta app: server y ReplicaSet que lo adopta"
    ejecutar cat 2-pod-server.yaml
    ejecutar kubectl apply -f 2-pod-server.yaml
    pods_listos app=server
    ejecutar cat 2-rs-server.yaml
    ejecutar kubectl apply -f 2-rs-server.yaml
    sleep 3
    ejecutar kubectl get rs rs-server
    ejecutar kubectl get pods --show-labels
    pausa
    echo -e "\n   ¿Qué pod gestiona el ReplicaSet? Lo indica ownerReferences en el pod:"
    ejecutar kubectl get pod manual-server -o 'jsonpath={.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}'
    echo -e "\n\033[1;32m\$ kubectl describe pod manual-server | grep 'Controlled By'\033[0m"
    kubectl describe pod manual-server | grep 'Controlled By'
    pausa
}

actividad3() {
    titulo "3. ReplicaSet con 2 réplicas de un pod con 2 contenedores"
    ejecutar diff 2-rs-server.yaml 3-rs-server.yaml
    ejecutar kubectl apply -f 3-rs-server.yaml
    sleep 5; pods_listos app=server
    local columnas='POD:.metadata.name,CONTENEDORES:.spec.containers[*].name,CREADO_POR:.metadata.ownerReferences[0].name'
    ejecutar kubectl get pods -l app=server -o custom-columns="$columnas"
    ejecutar kubectl get pods -l app=server
    pausa
    echo -e "\n   El ReplicaSet sólo garantiza el número de réplicas: no cambia los pods que"
    echo "   ya existen. manual-server sigue con un contenedor. Solución manual: borrarlo"
    echo "   para que el ReplicaSet lo vuelva a crear con la plantilla nueva."
    ejecutar kubectl delete pod manual-server
    sleep 5; pods_listos app=server
    ejecutar kubectl get pods -l app=server -o custom-columns="$columnas"
    local pod
    pod=$(kubectl get pods -l app=server -o jsonpath='{.items[0].metadata.name}')
    ejecutar kubectl logs "$pod" -c comprobador --tail=3
    pausa
}

imagen_web() { kubectl get deployment web -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'; }

actividad4() {
    titulo "4. Deployment con 3 réplicas y actualización a python:3.6-alpine"
    ejecutar cat 4-deployment-v1.yaml
    ejecutar kubectl apply -f 4-deployment-v1.yaml
    ejecutar kubectl rollout status deployment/web --timeout=180s
    ejecutar kubectl get deployment,rs,pods -l app=web
    pausa
    ejecutar diff 4-deployment-v1.yaml 4-deployment-v2.yaml
    ejecutar kubectl apply -f 4-deployment-v2.yaml
    echo "   La actualización es gradual (RollingUpdate): rollout status la sigue paso a paso"
    ejecutar kubectl rollout status deployment/web --timeout=300s
    ejecutar kubectl get rs -l app=web
    ejecutar kubectl get pods -l app=web
    echo -e "\n\033[1;32m\$ kubectl describe deployment web | sed -n '/^Events/,\$p'\033[0m"
    kubectl describe deployment web | sed -n '/^Events/,$p'
    echo -e "\n   Registro de uno de los pods nuevos (el servidor web de python):"
    ejecutar kubectl logs deployment/web
    pausa
}

actividad5() {
    titulo "5. Actualización a python:3.7-alpine, historial y vuelta a la versión 1"
    ejecutar diff 4-deployment-v2.yaml 5-deployment-v3.yaml
    ejecutar kubectl apply -f 5-deployment-v3.yaml
    ejecutar kubectl rollout status deployment/web --timeout=300s
    ejecutar kubectl get pods -l app=web
    ejecutar kubectl rollout history deployment/web
    ejecutar kubectl rollout history deployment/web --revision=2
    pausa
    echo "   Vuelta a la versión 1 sin tocar el manifiesto: rollout undo"
    ejecutar kubectl rollout undo deployment/web --to-revision=1
    ejecutar kubectl rollout status deployment/web --timeout=300s
    ejecutar kubectl get rs,pods -l app=web
    echo -e "\n\033[1;32m\$ kubectl get deployment web -o jsonpath='{...image}'\033[0m"
    imagen_web
    ejecutar kubectl rollout history deployment/web
    pausa
}

limpiar() {
    kubectl delete deployment web --ignore-not-found
    kubectl delete rs rs-server --ignore-not-found
    kubectl delete pod nginx-pod manual-server --ignore-not-found
}

case "${1:-}" in
    preparar) preparar ;;
    1|2|3|4|5) comprobar_cluster; "actividad$1" ;;
    todas) comprobar_cluster; for i in 1 2 3 4 5; do "actividad$i"; done ;;
    limpiar) limpiar ;;
    *) sed -n '2,13p' "$0"; exit 1 ;;
esac
