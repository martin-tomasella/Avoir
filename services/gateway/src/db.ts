// Capa de DB del colector: conecta como rol `collector` (solo las 3 funciones de collector_api).
import pg from 'pg';
import type { Db } from './tcp.ts';

export function pgDb(url: string): Db {
  const pool = new pg.Pool({ connectionString: url, max: 10 });
  pool.on('error', (e) => console.error(JSON.stringify({ db: 'pool_error', err: e.message })));
  const one = async (sql: string, args: unknown[]) => (await pool.query(sql, args)).rows[0].r;
  return {
    list_protocols: () => one('select collector_api.list_protocols() as r', []),
    ingest_device: (p, id, msgs) => one('select collector_api.ingest_device($1, $2, $3) as r', [p, id, JSON.stringify(msgs)]),
    log_frames: (frames) => one('select collector_api.log_frames($1) as r', [JSON.stringify(frames)]),
  };
}
