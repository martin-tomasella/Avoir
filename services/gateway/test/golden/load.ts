// Carga de casos dorados: <proto>.json = [{def, transport, input:{hex|ascii}, session, expect}], defs/<def>.json.
import { readFileSync, readdirSync } from 'node:fs';

const dir = new URL('./', import.meta.url);
export const loadDef = (name: string) => JSON.parse(readFileSync(new URL(`defs/${name}.json`, dir), 'utf8'));
export const inputBuf = (i: { hex?: string; ascii?: string }) => i.hex !== undefined ? Buffer.from(i.hex, 'hex') : Buffer.from(i.ascii!, 'latin1');
export const loadCases = (file: string) => JSON.parse(readFileSync(new URL(file, dir), 'utf8'));
export const caseFiles = () => readdirSync(dir).filter((f) => f.endsWith('.json'));
