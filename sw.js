// Permite instalar la app. No guarda copias: siempre pide la versión más reciente a internet,
// así nunca se ven datos o pantallas viejas.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  if (e.request.mode !== 'navigate') return;
  e.respondWith(fetch(e.request).catch(() => new Response(
    '<!DOCTYPE html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Sin conexión</title><body style="font-family:system-ui;padding:40px;text-align:center"><h2>Sin conexión a internet</h2><p>La app necesita internet para mostrar tus datos. Revisa la conexión y vuelve a intentar.</p><button onclick="location.reload()" style="padding:10px 18px;border:0;border-radius:10px;background:#fcc131;font-weight:700">Reintentar</button></body>',
    {headers: {'Content-Type': 'text/html; charset=utf-8'}})));
});
