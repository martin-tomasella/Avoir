import { useSyncExternalStore } from "react";
import type { Theme } from "./map";

const KEY = "avoir.theme";
let theme: Theme = localStorage.getItem(KEY) === "light" ? "light" : "dark";
document.documentElement.dataset.theme = theme;
const subs = new Set<() => void>();

export function setTheme(t: Theme) {
  theme = t;
  localStorage.setItem(KEY, t);
  document.documentElement.dataset.theme = t;
  subs.forEach((f) => f());
}

export function useTheme(): Theme {
  return useSyncExternalStore((f) => (subs.add(f), () => subs.delete(f)), () => theme);
}
