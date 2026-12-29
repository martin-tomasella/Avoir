import type { ReactNode } from "react";
import type { LucideIcon } from "lucide-react";
import { STATE_LABEL, type State } from "../lib/data";

const BARS: Record<State, number> = { online: 3, recent: 2, offline: 0, alarm: 3 };

/** Firma visual de Avoir: barras de señal según qué tan fresco es el último dato. */
export function Signal({ state, size = 14 }: { state: State; size?: number }) {
  const n = BARS[state];
  return (
    <svg className={`sig s-${state}`} width={size} height={size} viewBox="0 0 14 14" aria-hidden="true">
      {[0, 1, 2].map((i) => (
        <rect key={i} x={1 + i * 4.5} y={9 - i * 3.5} width="3" height={4 + i * 3.5} rx="1" className={i < n ? "on" : "off"} />
      ))}
    </svg>
  );
}

export function StateTag({ state }: { state: State }) {
  return (
    <span className={`tag t-${state}`}>
      <Signal state={state} size={12} />
      {STATE_LABEL[state]}
    </span>
  );
}

export function Empty({ icon: Icon, title, children }: { icon: LucideIcon; title: string; children?: ReactNode }) {
  return (
    <div className="empty" role="status">
      <Icon size={22} aria-hidden="true" />
      <b>{title}</b>
      {children && <p>{children}</p>}
    </div>
  );
}

export function PageHead({ title, sub, children }: { title: string; sub?: ReactNode; children?: ReactNode }) {
  return (
    <header className="ph">
      <div>
        <h1>{title}</h1>
        {sub && <p className="sub">{sub}</p>}
      </div>
      {children && <div className="ph-actions">{children}</div>}
    </header>
  );
}
