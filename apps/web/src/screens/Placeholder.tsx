import type { LucideIcon } from "lucide-react";

export function Placeholder({ title, note, icon: Icon }: { title: string; note: string; icon: LucideIcon }) {
  return (
    <div className="soon">
      <div className="soon-card">
        <Icon size={26} aria-hidden="true" />
        <h1>{title}</h1>
        <p>{note}</p>
        <span className="pill">Próximamente</span>
      </div>
    </div>
  );
}
