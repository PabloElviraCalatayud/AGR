# Servidor web del laboratorio: SSR-master-server sobre Node.js 22
FROM node:22-alpine
RUN apk add --no-cache git
RUN git clone --depth 1 https://github.com/gisai/SSR-master-server.git /opt/ssr-master-server \
 && cd /opt/ssr-master-server \
 && npm install --omit=dev --no-audit --no-fund \
 && mkdir -p public/logs
WORKDIR /opt/ssr-master-server
EXPOSE 3000
# La ruta por defecto hacia RA se pone al arrancar (variable PASARELA).
# Se lanza "node app.js": "npm start" falla con EADDRINUSE (doble listen).
CMD ["sh", "-c", "ip route replace default via $PASARELA && exec node app.js"]
