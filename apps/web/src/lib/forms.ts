// Formularios: form_template.schema = {"fields":[{key,label,type,required,options?}]}
export const FIELD_TYPES = ["text", "textarea", "number", "select", "checkbox", "date"] as const;
export type FieldType = (typeof FIELD_TYPES)[number];
export type FormField = { key: string; label: string; type: FieldType; required: boolean; options?: string[] };
export type FormSchema = { fields: FormField[] };

export const TYPE_LABEL: Record<FieldType, string> = {
  text: "Texto corto", textarea: "Texto largo", number: "Número", select: "Lista de opciones", checkbox: "Casilla sí/no", date: "Fecha",
};
export const MAX_FIELDS = 50;
export const KEY_RE = /^[a-z0-9_]{1,40}$/;

/** Clave a partir de la etiqueta: sin tildes, [a-z0-9_], única entre `taken`. */
export function slugKey(label: string, taken: Iterable<string> = []): string {
  const used = new Set(taken);
  const base = label.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
    .replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "").slice(0, 36) || "campo";
  let k = base;
  for (let n = 2; used.has(k); n++) k = `${base}_${n}`;
  return k;
}

/** Lee lo guardado sin confiar en su forma (plantillas viejas o editadas a mano). */
export function readSchema(raw: unknown): FormSchema {
  const f = (raw as { fields?: unknown })?.fields;
  return { fields: Array.isArray(f) ? (f as FormField[]) : [] };
}

/** Errores en castellano; lista vacía = válido para guardar. */
export function validateSchema(s: unknown): string[] {
  const fields = (s as { fields?: unknown })?.fields;
  if (!Array.isArray(fields)) return ["El formulario no tiene lista de campos."];
  const errs: string[] = [];
  if (!fields.length) errs.push("Agregá al menos un campo.");
  if (fields.length > MAX_FIELDS) errs.push(`Máximo ${MAX_FIELDS} campos (hay ${fields.length}).`);
  const seen = new Set<string>();
  fields.forEach((f: Partial<FormField>, i) => {
    const at = `Campo ${i + 1}${f?.label ? ` (“${f.label}”)` : ""}:`;
    if (!f || typeof f !== "object") { errs.push(`${at} no es válido.`); return; }
    if (typeof f.label !== "string" || !f.label.trim()) errs.push(`${at} falta la etiqueta.`);
    else if (f.label.length > 120) errs.push(`${at} la etiqueta supera 120 caracteres.`);
    if (typeof f.key !== "string" || !KEY_RE.test(f.key)) errs.push(`${at} la clave solo admite a-z, 0-9 y _ (hasta 40).`);
    else if (seen.has(f.key)) errs.push(`${at} la clave “${f.key}” está repetida.`);
    else seen.add(f.key);
    if (!FIELD_TYPES.includes(f.type as FieldType)) errs.push(`${at} tipo desconocido.`);
    if (typeof f.required !== "boolean") errs.push(`${at} falta indicar si es obligatorio.`);
    if (f.type === "select") {
      const o = f.options;
      if (!Array.isArray(o) || !o.length) errs.push(`${at} agregá al menos una opción.`);
      else if (o.some((x) => typeof x !== "string" || !x.trim())) errs.push(`${at} hay opciones vacías.`);
      else if (new Set(o).size !== o.length) errs.push(`${at} hay opciones repetidas.`);
    } else if (f.options !== undefined) errs.push(`${at} solo las listas llevan opciones.`);
  });
  return errs;
}

/** Normaliza antes de guardar: recorta textos y saca `options` de lo que no es lista. */
export function cleanSchema(s: FormSchema): FormSchema {
  return {
    fields: s.fields.map(({ key, label, type, required, options }) => ({
      key, label: label.trim(), type, required,
      ...(type === "select" ? { options: (options ?? []).map((o) => o.trim()) } : {}),
    })),
  };
}

/** Valor de un envío para mostrar o exportar. */
export const fmtVal = (v: unknown) => v === true ? "Sí" : v === false ? "No" : v == null || v === "" ? "—" : typeof v === "object" ? JSON.stringify(v) : String(v);
