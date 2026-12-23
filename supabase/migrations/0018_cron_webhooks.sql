-- Despachador de webhooks cada minuto vía pg_cron + pg_net (la clave anon es pública; la función solo procesa lo vencido).
create extension if not exists pg_net;
create extension if not exists pg_cron;
select cron.schedule('webhook-dispatch', '* * * * *', $$
  select net.http_post(
    url := 'https://ohmovnyeypeppswqxzhx.supabase.co/functions/v1/webhook-dispatch',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9obW92bnlleXBlcHBzd3F4emh4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQzNTQ1ODMsImV4cCI6MjA4OTkzMDU4M30.5jAlLgZkKNAv3-MhcyfVuGQQV6Q2lzfw2BaMTz_VRQU'),
    body := '{}'::jsonb, timeout_milliseconds := 30000)
$$);
