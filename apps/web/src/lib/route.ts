import { useEffect, useState } from "react";

// Ruteo por hash (#/recorridos?asset=…&r=hoy): sin dependencias y sin tocar nginx.
export type Route = { screen: string; params: URLSearchParams };

function parse(): Route {
  const [path, q = ""] = location.hash.replace(/^#\/?/, "").split("?");
  return { screen: path || "mapa", params: new URLSearchParams(q) };
}

export function useRoute(): Route {
  const [r, setR] = useState(parse);
  useEffect(() => {
    const on = () => setR(parse());
    addEventListener("hashchange", on);
    return () => removeEventListener("hashchange", on);
  }, []);
  return r;
}

export function href(screen: string, params?: Record<string, string>): string {
  const q = params ? new URLSearchParams(params).toString() : "";
  return `#/${screen}${q ? "?" + q : ""}`;
}
