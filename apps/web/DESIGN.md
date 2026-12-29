# Avoir web — dirección de diseño

**Escena de uso:** operadores de un centro de monitoreo en turnos largos, con poca luz y varias pantallas, y admins de empresa en la oficina. Por eso arranca en **modo oscuro "carbón"** (negro neutro, acento fucsia; el claro se elige desde la barra superior y queda guardado). Es una interfaz de **operación**: los datos van primero, el color se reserva para el estado y la marca se nota en los detalles.

## Firma: la señal
Cada activo y cada equipo muestran **barras de señal** que indican qué tan reciente es su último dato: 3 barras = en línea (< 2 min), 2 = reciente (< 30 min), 0 = sin reporte, y rojo si hay una alarma abierta. Aparecen en la lista, la ficha, el topbar y el diagnóstico (`components/ui.tsx → Signal`). Ningún otro elemento compite con ellas.

## Tokens (`src/styles.css`)
| Rol | Oscuro | Claro |
|---|---|---|
| Fondo / superficie / superficie 2 | `#0c0b0d` / `#141316` / `#1b1a1e` | `#eef2f5` / `#fff` / `#f4f7f9` |
| Línea | `#29272d` | `#d9e1e7` |
| Texto / secundario | `#eeecf0` / `#a7a3ad` | `#0f1b22` / `#4b5d69` |
| Acento (fucsia, separado de los estados) | `#e86bd8` | `#3a4bd0` |
| En línea / reciente / sin reporte / alarma | `#3dd68c` `#edb43f` `#8a8590` `#ff5468` | `#0f8250` `#946000` `#5b6974` `#c91d36` |

Todo el texto cumple AA sobre su superficie. Cada estado tiene una variante `-soft` para fondos de etiqueta.

- **Tipografía:** IBM Plex Sans Variable (interfaz; los títulos usan el eje de ancho al 85 %, más compactos), JetBrains Mono Variable **solo** para números, horas e identificadores (cifras tabulares). Ambas se sirven localmente con @fontsource. Escala: 11,5 / 12,5 / 14 / 16 / 20 / 26 px.
- **Espaciado** 4/8/12/16/24/32 · **radios** 6/10/14 · dos sombras (con desplazamiento y desenfoque).
- **Movimiento:** solo cuando informa algo: el pulso de una alarma abierta, la campana del topbar con alarmas y el cursor del recorrido. Se desactiva con `prefers-reduced-motion`.

## Mapa
Teselas estándar de OpenStreetMap, sin API key, con su atribución visible. Claro: las teselas tal cual. Oscuro: las mismas teselas invertidas y desaturadas **por el renderer** (`lib/map.ts → osm`, propiedades `raster-*`), no con un filtro CSS, para que recorridos y marcadores conserven sus colores reales. `VITE_MAP_STYLE` con un estilo de otro proveedor se usa tal cual en ambos temas. El servidor público de OSM es para uso moderado: con muchos operadores conectados, pasar a un proveedor de teselas o a un servidor propio.

## Reglas
- El color es estado; el acento marca selección y acciones principales.
- Los vacíos y errores dicen qué pasó y dónde seguir (por ejemplo: "revisá Diagnóstico").
- Nada de scroll horizontal: las tablas se desplazan dentro de su tarjeta; en ≤ 860 px el menú y la lista de activos pasan a paneles deslizables.
