import { lazy, Suspense, useEffect, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import {
  Map as MapIcon, Siren, Route as RouteIcon, ListChecks, ClipboardList, Truck, Hexagon, MapPin,
  CalendarClock, Users, Activity, LogOut, Sun, Moon, PanelLeftClose, PanelLeftOpen, Menu, type LucideIcon,
  Tags, UserCheck, MessageSquare, Building2, CalendarCheck, Package, ShoppingCart, TrendingUp, BarChart3, Plug,
  ShieldAlert, Footprints, Navigation, CalendarClock as CalendarRepeat, Bluetooth, Palette, BellRing, Sparkles,
} from "lucide-react";
import { supabase } from "../lib/supabase";
import { FleetProvider, useFleet } from "../lib/fleet";
import { useRoute, href } from "../lib/route";
import { setTheme, useTheme } from "../lib/theme";
import { Signal } from "./ui";
import { MeProvider } from "../lib/me";

const MapScreen = lazy(() => import("../screens/MapScreen"));
const AlarmsScreen = lazy(() => import("../screens/AlarmsScreen"));
const TracksScreen = lazy(() => import("../screens/TracksScreen"));
const DiagnosticsScreen = lazy(() => import("../screens/DiagnosticsScreen"));
const AssetsScreen = lazy(() => import("../screens/AssetsScreen"));
const TasksScreen = lazy(() => import("../screens/TasksScreen"));
const FormsScreen = lazy(() => import("../screens/FormsScreen"));
const GeozonesScreen = lazy(() => import("../screens/GeozonesScreen"));
const PointsScreen = lazy(() => import("../screens/PointsScreen"));
const SchedulesScreen = lazy(() => import("../screens/SchedulesScreen"));
const UsersScreen = lazy(() => import("../screens/UsersScreen"));
const AttendanceScreen = lazy(() => import("../screens/AttendanceScreen"));
const MessagesScreen = lazy(() => import("../screens/MessagesScreen"));
const ClientsScreen = lazy(() => import("../screens/ClientsScreen"));
const VisitsScreen = lazy(() => import("../screens/VisitsScreen"));
const ProductsScreen = lazy(() => import("../screens/ProductsScreen"));
const OrdersScreen = lazy(() => import("../screens/OrdersScreen"));
const OpportunitiesScreen = lazy(() => import("../screens/OpportunitiesScreen"));
const ReportsScreen = lazy(() => import("../screens/ReportsScreen"));
const TaskTypesScreen = lazy(() => import("../screens/TaskTypesScreen"));
const IntegrationsScreen = lazy(() => import("../screens/IntegrationsScreen"));
const LoneWorkerScreen = lazy(() => import("../screens/LoneWorkerScreen"));
const PatrolsScreen = lazy(() => import("../screens/PatrolsScreen"));
const RoutesScreen = lazy(() => import("../screens/RoutesScreen"));
const ReportSchedulesScreen = lazy(() => import("../screens/ReportSchedulesScreen"));
const BleScreen = lazy(() => import("../screens/BleScreen"));
const CopilotoScreen = lazy(() => import("../screens/CopilotoScreen"));
const AvisosScreen = lazy(() => import("../screens/AvisosScreen"));
const BrandingScreen = lazy(() => import("../screens/BrandingScreen"));
const ReceiptScreen = lazy(() => import("../screens/ReceiptScreen"));

type Item = { k: string; label: string; icon: LucideIcon };
type Brand = { name?: string; logo_url?: string; accent?: string };
const NAV: { grp: string; items: Item[] }[] = [
  { grp: "Operación", items: [
    { k: "mapa", label: "Mapa en vivo", icon: MapIcon },
    { k: "alarmas", label: "Alarmas", icon: Siren },
    { k: "recorridos", label: "Recorridos", icon: RouteIcon },
    { k: "hombre-solo", label: "Hombre solo", icon: ShieldAlert },
    { k: "rondas", label: "Rondas", icon: Footprints },
  ]},
  { grp: "Campo", items: [
    { k: "tareas", label: "Tareas", icon: ListChecks },
    { k: "formularios", label: "Formularios", icon: ClipboardList },
    { k: "asistencia", label: "Asistencia", icon: UserCheck },
    { k: "mensajes", label: "Mensajes", icon: MessageSquare },
  ]},
  { grp: "Comercial", items: [
    { k: "clientes", label: "Clientes", icon: Building2 },
    { k: "visitas", label: "Visitas", icon: CalendarCheck },
    { k: "ruteo", label: "Ruteo de visitas", icon: Navigation },
    { k: "productos", label: "Productos", icon: Package },
    { k: "pedidos", label: "Pedidos", icon: ShoppingCart },
    { k: "oportunidades", label: "Oportunidades", icon: TrendingUp },
  ]},
  { grp: "Análisis", items: [
    { k: "copiloto", label: "Copiloto", icon: Sparkles },
    { k: "reportes", label: "Reportes", icon: BarChart3 },
    { k: "reportes-programados", label: "Reportes programados", icon: CalendarRepeat },
  ]},
  { grp: "Configuración", items: [
    { k: "activos", label: "Activos", icon: Truck },
    { k: "geozonas", label: "Geozonas", icon: Hexagon },
    { k: "puntos", label: "Puntos de control", icon: MapPin },
    { k: "tipos", label: "Tipos de tarea", icon: Tags },
    { k: "jornadas", label: "Jornadas", icon: CalendarClock },
    { k: "usuarios", label: "Usuarios", icon: Users },
    { k: "avisos", label: "Avisos", icon: BellRing },
    { k: "integraciones", label: "Integraciones", icon: Plug },
    { k: "beacons", label: "Activos con beacon", icon: Bluetooth },
    { k: "marca", label: "Marca", icon: Palette },
  ]},
  { grp: "Sistema", items: [
    { k: "diagnostico", label: "Diagnóstico", icon: Activity },
  ]},
];
const ITEMS = NAV.flatMap((g) => g.items);

export function Shell({ session }: { session: Session }) {
  return (
    <MeProvider userId={session.user.id}>
      <FleetProvider>
        <Frame session={session} />
      </FleetProvider>
    </MeProvider>
  );
}

function Frame({ session }: { session: Session }) {
  const route = useRoute();
  const [collapsed, setCollapsed] = useState(() => localStorage.getItem("avoir.nav") === "min");
  const [drawer, setDrawer] = useState(false);
  const [company, setCompany] = useState("");
  const [brand, setBrand] = useState<Brand>({});
  const item = ITEMS.find((i) => i.k === route.screen) ?? ITEMS[0];

  useEffect(() => {
    supabase.from("company").select("name,settings").limit(1).maybeSingle().then(({ data }) => {
      if (data?.name) setCompany(data.name);
      const b = (data?.settings as { branding?: Brand } | null)?.branding;
      if (b) { setBrand(b); if (b.accent) document.documentElement.style.setProperty("--accent", b.accent); }
    });
  }, []);
  useEffect(() => setDrawer(false), [route.screen]);
  useEffect(() => { document.title = `${item.label} · ${brand.name || "Avoir"}`; }, [item, brand]);

  function toggle() {
    localStorage.setItem("avoir.nav", collapsed ? "full" : "min");
    setCollapsed(!collapsed);
  }

  return (
    <div className={"app" + (collapsed ? " min" : "") + (drawer ? " drawer" : "")}>
      <a className="skip" href="#main">Ir al contenido</a>
      <aside className="side" aria-label="Navegación principal">
        <div className="brand">
          {brand.logo_url ? <img src={brand.logo_url} alt="" width={26} height={26} style={{ borderRadius: 6, objectFit: "contain" }} /> : <Logo />}
          <b>{brand.name || "Avoir"}</b>
          <button className="icon-btn collapse" onClick={toggle} aria-label={collapsed ? "Expandir menú" : "Contraer menú"} title={collapsed ? "Expandir menú" : "Contraer menú"}>
            {collapsed ? <PanelLeftOpen size={16} /> : <PanelLeftClose size={16} />}
          </button>
        </div>
        <nav>
          {NAV.map((g) => (
            <div className="grp" key={g.grp}>
              <div className="grp-t">{g.grp}</div>
              {g.items.map((it) => (
                <a key={it.k} href={href(it.k)} className={"nav-i" + (it.k === item.k ? " on" : "")}
                   aria-current={it.k === item.k ? "page" : undefined} title={collapsed ? it.label : undefined}>
                  <it.icon size={17} aria-hidden="true" />
                  <span>{it.label}</span>
                </a>
              ))}
            </div>
          ))}
        </nav>
      </aside>
      <div className="scrim" onClick={() => setDrawer(false)} aria-hidden="true" />
      <TopBar session={session} company={company} onMenu={() => setDrawer(true)} />
      <main id="main" className="main" tabIndex={-1}>
        <Suspense fallback={<div className="loading" role="status">Cargando…</div>}>
          {route.screen === "comprobante" ? <ReceiptScreen params={route.params} />
            : item.k === "mapa" ? <MapScreen params={route.params} />
            : item.k === "alarmas" ? <AlarmsScreen />
            : item.k === "recorridos" ? <TracksScreen params={route.params} />
            : item.k === "diagnostico" ? <DiagnosticsScreen />
            : item.k === "tareas" ? <TasksScreen />
            : item.k === "formularios" ? <FormsScreen />
            : item.k === "geozonas" ? <GeozonesScreen />
            : item.k === "puntos" ? <PointsScreen />
            : item.k === "jornadas" ? <SchedulesScreen />
            : item.k === "usuarios" ? <UsersScreen />
            : item.k === "asistencia" ? <AttendanceScreen />
            : item.k === "mensajes" ? <MessagesScreen />
            : item.k === "clientes" ? <ClientsScreen />
            : item.k === "visitas" ? <VisitsScreen />
            : item.k === "productos" ? <ProductsScreen />
            : item.k === "pedidos" ? <OrdersScreen />
            : item.k === "oportunidades" ? <OpportunitiesScreen />
            : item.k === "reportes" ? <ReportsScreen />
            : item.k === "tipos" ? <TaskTypesScreen />
            : item.k === "copiloto" ? <CopilotoScreen />
            : item.k === "avisos" ? <AvisosScreen />
            : item.k === "integraciones" ? <IntegrationsScreen />
            : item.k === "hombre-solo" ? <LoneWorkerScreen />
            : item.k === "rondas" ? <PatrolsScreen />
            : item.k === "ruteo" ? <RoutesScreen />
            : item.k === "reportes-programados" ? <ReportSchedulesScreen />
            : item.k === "beacons" ? <BleScreen />
            : item.k === "marca" ? <BrandingScreen />
            : <AssetsScreen />}
        </Suspense>
      </main>
    </div>
  );
}

function TopBar({ session, company, onMenu }: { session: Session; company: string; onMenu: () => void }) {
  const { assets, openAlarms, rt } = useFleet();
  const theme = useTheme();
  const online = assets.filter((a) => a.fresh === "online").length;
  const name = (session.user.user_metadata?.full_name as string) || session.user.email || "Usuario";
  const initials = name.split(/[\s@.]+/).map((s) => s[0]).filter(Boolean).slice(0, 2).join("").toUpperCase();
  const rtLabel = rt === "live" ? "En vivo" : rt === "down" ? "Sin conexión en vivo" : "Conectando…";

  return (
    <header className="top">
      <button className="icon-btn menu" onClick={onMenu} aria-label="Abrir menú"><Menu size={18} /></button>
      <div className="tenant" title="Empresa">{company || "—"}</div>
      <div className="kpis">
        <a className="kpi" href={href("mapa")} title="Activos en línea (reportaron hace menos de 2 min) sobre el total">
          <Signal state={online ? "online" : "offline"} />
          <b className="num">{online}<span>/{assets.length}</span></b>
          <span className="kpi-l">en línea</span>
        </a>
        <a className={"kpi" + (openAlarms ? " hot" : "")} href={href("alarmas")} title="Alarmas abiertas">
          <Siren size={15} aria-hidden="true" />
          <b className="num">{openAlarms}</b>
          <span className="kpi-l">{openAlarms === 1 ? "alarma abierta" : "alarmas abiertas"}</span>
        </a>
      </div>
      <div className="sp" />
      <span className={"rt rt-" + rt} role="status" title="Actualización en tiempo real (Supabase Realtime)">
        <span className="dot" aria-hidden="true" />
        <span className="rt-l">{rtLabel}</span>
      </span>
      <button className="icon-btn" onClick={() => setTheme(theme === "dark" ? "light" : "dark")}
              aria-label={theme === "dark" ? "Cambiar a modo claro" : "Cambiar a modo oscuro"}>
        {theme === "dark" ? <Sun size={16} /> : <Moon size={16} />}
      </button>
      <div className="me" title={name}>
        <span className="avatar" aria-hidden="true">{initials}</span>
        <span className="me-n">{name}</span>
      </div>
      <button className="icon-btn" onClick={() => supabase.auth.signOut()} aria-label="Salir" title="Salir">
        <LogOut size={16} />
      </button>
    </header>
  );
}

export function Logo() {
  // Marca: un punto de posición dentro de dos anillos de alcance.
  return (
    <svg className="logo" width="26" height="26" viewBox="0 0 26 26" aria-hidden="true">
      <circle cx="13" cy="13" r="11.5" fill="none" stroke="currentColor" strokeOpacity=".35" />
      <circle cx="13" cy="13" r="7" fill="none" stroke="currentColor" strokeOpacity=".7" />
      <circle cx="13" cy="13" r="3" fill="currentColor" />
    </svg>
  );
}
