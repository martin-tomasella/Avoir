FROM node:22-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY src ./src
# En contenedor siempre va detrás del proxy: sin TRUST_PROXY todos los teléfonos contarían como una sola IP.
ENV NODE_ENV=production PORT=8080 TRUST_PROXY=1
USER node
EXPOSE 8080
# Trackers: un puerto por protocolo (assign_port), tcp o udp.
EXPOSE 5000-5049/tcp 5000-5049/udp
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- "http://127.0.0.1:${PORT}/healthz" || exit 1
CMD ["node", "--experimental-strip-types", "src/main.ts"]
