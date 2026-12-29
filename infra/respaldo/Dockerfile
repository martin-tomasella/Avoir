FROM postgres:17-alpine
RUN apk add --no-cache age busybox-extras
COPY respaldo.sh restaurar.sh /usr/local/bin/
VOLUME /respaldos
EXPOSE 8080
# Sin copia nueva en 7 h, el contenedor figura enfermo.
HEALTHCHECK --interval=10m --start-period=10m CMD [ -n "$(find /respaldos -name '*.dump.age' -mmin -420)" ]
ENTRYPOINT ["sh", "/usr/local/bin/respaldo.sh"]
