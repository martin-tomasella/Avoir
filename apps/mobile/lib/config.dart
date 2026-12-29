// Endpoints (compartidos por la UI y el servicio en primer plano).
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://ohmovnyeypeppswqxzhx.supabase.co',
);
// Clave publishable (pública por diseño; la protección es RLS).
const supabaseKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_9U71UpqT8_-ZAUTSJ8o_Gw_S1vFhxDb',
);
const collectorUrl = String.fromEnvironment(
  'COLLECTOR_URL',
  defaultValue: 'https://auxiliares007-avoir-colector.z8ixjp.easypanel.host',
);
// ponytail: sin certificate pinning en el piloto; agregarlo (SecurityContext con
// el CA/hash del colector) antes de producción.

const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.4.0');
