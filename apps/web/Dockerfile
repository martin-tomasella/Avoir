# Producción: Vercel (vercel.json, rama piloto). Este Dockerfile queda para EasyPanel o un servidor propio.
# Build
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
ARG VITE_SUPABASE_URL
ARG VITE_SUPABASE_ANON_KEY
ARG VITE_MAP_STYLE=
ARG VITE_COLLECTOR_URL=https://auxiliares007-avoir-colector.z8ixjp.easypanel.host
RUN npm run build

# Serve
FROM nginx:alpine
ARG VITE_MAP_STYLE=
ARG VITE_COLLECTOR_URL=https://auxiliares007-avoir-colector.z8ixjp.easypanel.host
COPY nginx.conf /etc/nginx/conf.d/default.conf
# CSP: suma el origen del estilo de mapa propio, si hay (OpenStreetMap ya está permitido)
# y reemplaza el origen del colector por el configurado.
RUN map=$(echo "$VITE_MAP_STYLE" | sed -E 's#^(https?://[^/]+).*#\1#') \
 && col=$(echo "$VITE_COLLECTOR_URL" | sed -E 's#^(https?://[^/]+).*#\1#') \
 && sed -i "s#https://auxiliares007-avoir-colector.z8ixjp.easypanel.host#$col#g" /etc/nginx/conf.d/default.conf \
 && if [ -n "$map" ]; then sed -i "s#https://tile.openstreetmap.org#https://tile.openstreetmap.org $map#g" /etc/nginx/conf.d/default.conf; fi
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
