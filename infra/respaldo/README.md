# Copia externa de la base

Cada 6 h copia la base completa, cifrada, al VPS (otro proveedor que Supabase). Guarda 30 días.
La clave que descifra **no** está en el VPS ni en este repo: sin ella las copias no se pueden leer ni restaurar.

## Instalar (una vez)
1. Supabase → SQL Editor, con una contraseña larga propia. Es un usuario que solo puede leer:
   ```sql
   create role respaldo login password 'LA_CONTRASEÑA' bypassrls in role pg_read_all_data;
   ```
2. EasyPanel → proyecto `auxiliares007` → servicio App `avoir-respaldo`: este repo, rama `piloto`, carpeta `infra/respaldo`, Dockerfile.
   Volumen en `/respaldos`, dominio al puerto 8080 y estas variables:
   - `DATABASE_URL`: la de Supabase → Connect → Session pooler, con usuario `respaldo.ohmovnyeypeppswqxzhx`.
   - `AGE_RECIPIENT=age1cg79qslyv6sm5yljag6490g5v857s9ppytyp06hvuhv9jcssj43qs57w5d` (pública)
3. GitHub → Settings → Variables → Actions: `RESPALDO_URL` = el dominio del paso 2. El workflow `monitoreo` avisa si la copia se atrasa.

## Restaurar
En un proyecto **nuevo** de Supabase (el script se niega si el destino ya tiene datos de Avoir):
```sh
sh restaurar.sh /respaldos/avoir-FECHA clave.txt "postgresql://postgres.<ref>:<contraseña>@<pooler>:5432/postgres"
```
Después: activar las tareas programadas (el script dice cómo), publicar las Edge Functions con sus secretos, cambiar la URL y la clave
del proyecto en la web, el colector y la app, y crear en vault `contaduria_clave`.
Los archivos de Storage no se copian: hoy son solo reportes, que se vuelven a generar.
