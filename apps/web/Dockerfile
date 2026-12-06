# Build
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
ARG VITE_SUPABASE_URL
ARG VITE_SUPABASE_ANON_KEY
ARG VITE_MAP_STYLE=https://tiles.openfreemap.org/styles/liberty
ARG VITE_COLLECTOR_URL=https://auxiliares007-avoir-colector.z8ixjp.easypanel.host
RUN npm run build

# Serve
FROM nginx:alpine
ARG VITE_MAP_STYLE=https://tiles.openfreemap.org/styles/liberty
ARG VITE_COLLECTOR_URL=https://auxiliares007-avoir-colector.z8ixjp.easypanel.host
COPY nginx.conf /etc/nginx/conf.d/default.conf
# CSP: suma el origen del estilo de mapa (si no es OpenFreeMap, que ya está: el modo oscuro lo usa)
# y reemplaza el origen del colector por el configurado.
RUN map=$(echo "$VITE_MAP_STYLE" | sed -E 's#^(https?://[^/]+).*#\1#') \
 && col=$(echo "$VITE_COLLECTOR_URL" | sed -E 's#^(https?://[^/]+).*#\1#') \
 && sed -i "s#https://auxiliares007-avoir-colector.z8ixjp.easypanel.host#$col#g" /etc/nginx/conf.d/default.conf \
 && if [ "$map" != "https://tiles.openfreemap.org" ]; then sed -i "s#https://tiles.openfreemap.org#https://tiles.openfreemap.org $map#g" /etc/nginx/conf.d/default.conf; fi
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
