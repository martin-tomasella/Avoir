import { describe, expect, it } from "vitest";
import { polygonWkt, pointWkt, circleRing, parsePoint, selfIntersects } from "./geo";
import { validateSchema, slugKey, cleanSchema } from "./forms";
import { csvCell, toCsvTable } from "./csv";
import { parseRanges, summarize, formatRanges } from "./schedule";

describe("WKT", () => {
  it("cierra el anillo del polígono", () => {
    expect(polygonWkt([[-58.1, -34.1], [-58.2, -34.1], [-58.2, -34.2]]))
      .toBe("SRID=4326;POLYGON((-58.1 -34.1, -58.2 -34.1, -58.2 -34.2, -58.1 -34.1))");
  });
  it("no duplica el cierre si ya está cerrado", () => {
    expect(polygonWkt([[0, 0], [1, 0], [1, 1], [0, 0]])).toBe("SRID=4326;POLYGON((0 0, 1 0, 1 1, 0 0))");
  });
  it("rechaza menos de 3 puntos", () => expect(() => polygonWkt([[0, 0], [1, 1]])).toThrow());
  it("punto lon lat con 7 decimales", () => expect(pointWkt([-58.123456789, -34.5])).toBe("SRID=4326;POINT(-58.1234568 -34.5)"));
  it("círculo cerrado con el radio pedido", () => {
    const r = circleRing([-58.4, -34.6], 100, 8);
    expect(r).toHaveLength(9);
    expect(r[0]).toEqual(r[8]);
    expect(Math.abs(r[2][1] - -34.6) * 111_320).toBeCloseTo(100, 0);
  });
  it("detecta polígonos en moño", () => {
    expect(selfIntersects([[0, 0], [1, 0], [1, 1], [0, 1]])).toBe(false);
    expect(selfIntersects([[0, 0], [1, 1], [1, 0], [0, 1]])).toBe(true);
    expect(selfIntersects([[0, 0], [2, 0], [1, 1]])).toBe(false);
  });
  it("lee EWKB hex con SRID y GeoJSON", () => {
    // SRID=4326;POINT(-58.4 -34.6)
    expect(parsePoint("0101000020E61000003333333333334DC0CDCCCCCCCC4C41C0")).toEqual({ lon: -58.4, lat: -34.6 });
    expect(parsePoint({ type: "Point", coordinates: [1, 2] })).toEqual({ lon: 1, lat: 2 });
    expect(parsePoint(null)).toBeNull();
    expect(parsePoint("zz")).toBeNull();
  });
});

describe("schema de formulario", () => {
  const ok = { fields: [
    { key: "cliente", label: "Cliente", type: "text", required: true },
    { key: "estado", label: "Estado", type: "select", required: false, options: ["OK", "Falla"] },
  ] };
  it("acepta un schema válido", () => expect(validateSchema(ok)).toEqual([]));
  it("detecta claves inválidas y repetidas", () => {
    const e = validateSchema({ fields: [
      { key: "Mal Clave", label: "A", type: "text", required: false },
      { key: "x", label: "B", type: "text", required: false },
      { key: "x", label: "C", type: "text", required: false },
    ] });
    expect(e.join(" ")).toMatch(/Campo 1.*a-z/);
    expect(e.join(" ")).toMatch(/Campo 3.*repetida/);
  });
  it("exige opciones en listas y las prohíbe en otros tipos", () => {
    expect(validateSchema({ fields: [{ key: "a", label: "A", type: "select", required: false, options: [] }] })[0]).toMatch(/opción/);
    expect(validateSchema({ fields: [{ key: "a", label: "A", type: "number", required: false, options: ["x"] }] })[0]).toMatch(/solo las listas/);
    expect(validateSchema({ fields: [{ key: "a", label: "A", type: "select", required: false, options: ["x", "x"] }] })[0]).toMatch(/repetidas/);
  });
  it("tipos, etiqueta, vacío y máximo de campos", () => {
    expect(validateSchema({ fields: [{ key: "a", label: " ", type: "photo", required: false }] })).toHaveLength(2);
    expect(validateSchema({ fields: [] })[0]).toMatch(/al menos un campo/);
    expect(validateSchema(null)[0]).toMatch(/lista de campos/);
    const many = Array.from({ length: 51 }, (_, i) => ({ key: `k${i}`, label: "L", type: "text", required: false }));
    expect(validateSchema({ fields: many })[0]).toMatch(/Máximo 50/);
  });
  it("slugKey quita tildes y evita choques", () => {
    expect(slugKey("Número de póliza")).toBe("numero_de_poliza");
    expect(slugKey("Número de póliza", ["numero_de_poliza"])).toBe("numero_de_poliza_2");
    expect(slugKey("¿?")).toBe("campo");
  });
  it("cleanSchema recorta y saca opciones sobrantes", () => {
    expect(cleanSchema({ fields: [{ key: "a", label: " A ", type: "text", required: false, options: ["x"] }] }))
      .toEqual({ fields: [{ key: "a", label: "A", type: "text", required: false }] });
  });
});

describe("CSV", () => {
  it("escapa comillas, comas y saltos", () => {
    expect(csvCell('dijo "hola", chau')).toBe('"dijo ""hola"", chau"');
    expect(csvCell("a\nb")).toBe('"a\nb"');
    expect(csvCell(null)).toBe("");
    expect(csvCell(true)).toBe("true");
  });
  it("neutraliza fórmulas en textos pero no en números", () => {
    expect(csvCell("=HYPERLINK(1)")).toBe("'=HYPERLINK(1)");
    expect(csvCell(-5)).toBe("-5");
  });
  it("arma filas con CRLF", () => expect(toCsvTable([["a", 1], ["b", 2]])).toBe("a,1\r\nb,2"));
});

describe("editor de jornada", () => {
  it("parsea, normaliza y ordena rangos", () => {
    expect(parseRanges("14:00-18:00, 9:00–13:00")).toEqual({ ranges: [["09:00", "13:00"], ["14:00", "18:00"]] });
    expect(parseRanges("08.30 a 12.00")).toEqual({ ranges: [["08:30", "12:00"]] });
    expect(parseRanges("  ")).toEqual({ ranges: [] });
  });
  it("rechaza formato, orden y solapes", () => {
    expect(parseRanges("9 a 18")).toHaveProperty("error");
    expect(parseRanges("25:00–26:00")).toHaveProperty("error");
    expect(parseRanges("18:00–09:00")).toHaveProperty("error");
    expect(parseRanges("09:00–13:00, 12:00–18:00")).toHaveProperty("error");
  });
  it("resume días consecutivos iguales", () => {
    const h: [string, string][] = [["09:00", "18:00"]];
    expect(summarize({ mon: h, tue: h, wed: h, thu: h, fri: h, sat: [["09:00", "13:00"]] }))
      .toBe("Lun a Vie 09:00–18:00 · Sáb 09:00–13:00");
    expect(summarize({ mon: h, tue: h })).toBe("Lun y Mar 09:00–18:00");
    expect(summarize({})).toBe("Sin horarios");
    expect(formatRanges(undefined)).toBe("");
  });
});
