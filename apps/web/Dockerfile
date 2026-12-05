# Build
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
ARG VITE_SUPABASE_URL
ARG VITE_SUPABASE_ANON_KEY
ARG VITE_MAP_STYLE=https://demotiles.maplibre.org/style.json
RUN npm run build

# Serve
FROM nginx:alpine
ARG VITE_MAP_STYLE=https://demotiles.maplibre.org/style.json
COPY nginx.conf /etc/nginx/conf.d/default.conf
# Habilita en la CSP el origen del estilo/tiles configurado (por defecto demotiles.maplibre.org)
RUN origin=$(echo "$VITE_MAP_STYLE" | sed -E 's#^(https?://[^/]+).*#\1#') \
 && sed -i "s#https://demotiles.maplibre.org#$origin#g" /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
