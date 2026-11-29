#!/bin/sh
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
