// Códigos: conecta los buzones de Office 365 (permiso de solo lectura) y lee los correos de códigos y hogar.
//   POST /iniciar  (administrador)  devuelve la página de Microsoft donde se da el permiso
//   GET  /volver   (Microsoft)      guarda el permiso y vuelve a la app
//   POST /correo   (administrador)  trae un correo original del buzón para verlo en la app; no lo guarda ni marca el código como abierto
//   POST /leer     (cada 30 s, con clave)  lee lo nuevo de cada buzón
// Secretos: MS_TENANT, MS_CLIENT_ID, MS_CLIENT_SECRET
import { createClient } from 'npm:@supabase/supabase-js@2.119.2';
import { clasificar, leer } from './lectura.js';

const env = (k: string) => (Deno.env.get(k) || '').trim();
const URLB = env('SUPABASE_URL'), APP = 'https://app.marketitech.com', VOLVER = `${URLB}/functions/v1/codigos/volver`;
const db = createClient(URLB, env('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } });
const CORS = { 'access-control-allow-origin': APP, 'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type', 'access-control-allow-methods': 'POST, OPTIONS' };
const json = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, 'content-type': 'application/json' } });
const SCOPE = 'offline_access https://graph.microsoft.com/Mail.Read https://graph.microsoft.com/User.Read';
const listo = () => !!(env('MS_TENANT') && env('MS_CLIENT_ID') && env('MS_CLIENT_SECRET'));

async function token(p: Record<string, string>) {
  const r = await fetch(`https://login.microsoftonline.com/${encodeURIComponent(env('MS_TENANT'))}/oauth2/v2.0/token`, {
    method: 'POST', signal: AbortSignal.timeout(10000),
    body: new URLSearchParams({ client_id: env('MS_CLIENT_ID'), client_secret: env('MS_CLIENT_SECRET'), scope: SCOPE, ...p }),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) throw new Error(`Microsoft no dio acceso (${String(j.error || r.status)}${j.error_codes ? ' ' + j.error_codes[0] : ''})`);
  return j as { access_token: string; refresh_token?: string };
}
async function graph(t: string, ruta: string) {
  const r = await fetch('https://graph.microsoft.com/v1.0' + ruta, { headers: { authorization: `Bearer ${t}`, prefer: 'IdType="ImmutableId"' }, signal: AbortSignal.timeout(10000) });
  if (!r.ok) { await r.body?.cancel(); throw new Error(`No se pudo leer el correo (${r.status})`); }
  return await r.json();
}

// Comprueba que quien llama sea administrador del equipo; si no, devuelve la respuesta de error
async function admin(req: Request) {
  const jwt = (req.headers.get('authorization') || '').replace(/^Bearer /i, '');
  const yo = createClient(URLB, env('SUPABASE_ANON_KEY'), { global: { headers: { authorization: `Bearer ${jwt}` } }, auth: { persistSession: false } });
  const { data: u } = await db.auth.getUser(jwt);
  if (!u?.user) return json({ error: 'Vuelve a iniciar sesión.' }, 401);
  const [{ data: rol }, { data: dueno }] = await Promise.all([yo.rpc('mi_rol'), yo.rpc('cuenta_id')]);
  if (rol !== 'admin' || !dueno) return json({ error: 'Solo un administrador puede hacer esto.' }, 403);
  return { dueno: dueno as string, email: u.user.email };
}

async function iniciar(req: Request) {
  const a = await admin(req);
  if (a instanceof Response) return a;
  if (!listo()) return json({ falta: true });
  const estado = crypto.randomUUID() + crypto.randomUUID();
  const { error } = await db.from('buzones_estado').insert({ estado, user_id: a.dueno, por: a.email });
  if (error) return json({ error: 'No se pudo iniciar la conexión.' }, 500);
  const q = new URLSearchParams({ client_id: env('MS_CLIENT_ID'), response_type: 'code', redirect_uri: VOLVER, response_mode: 'query', scope: SCOPE, state: estado, prompt: 'select_account' });
  return json({ url: `https://login.microsoftonline.com/${encodeURIComponent(env('MS_TENANT'))}/oauth2/v2.0/authorize?${q}` });
}

async function volver(url: URL) {
  const ir = (r: string) => new Response(null, { status: 302, headers: { location: `${APP}/acceso/?correo=${r}#/codigos` } });
  const { data: e } = await db.from('buzones_estado').delete().eq('estado', url.searchParams.get('state') || '').gt('created_at', new Date(Date.now() - 900e3).toISOString()).select().maybeSingle();
  const code = url.searchParams.get('code');
  if (!e || !code) return ir('no');
  try {
    const t = await token({ grant_type: 'authorization_code', code, redirect_uri: VOLVER });
    const me = await graph(t.access_token, '/me?$select=mail,userPrincipalName');
    await graph(t.access_token, '/me/messages?$top=1&$select=id');   // comprueba que sí tenga buzón
    if (!t.refresh_token) throw new Error('Sin permiso permanente');
    const { error } = await db.rpc('buzon_guardar', { p_user: e.user_id, p_email: me.mail || me.userPrincipalName, p_token: t.refresh_token, p_por: e.por });
    if (error) throw error;
    return ir('ok');
  } catch (x) { console.error('volver', (x as Error).message); return ir('no'); }
}

async function correo(req: Request) {
  const a = await admin(req);
  if (a instanceof Response) return a;
  const { id } = await req.json().catch(() => ({}));
  const { data: c } = await db.from('codigos').select('mensaje_id').eq('id', String(id || '')).eq('user_id', a.dueno).maybeSingle();
  if (!c) return json({ error: 'No existe' }, 404);
  const { data: B } = await db.rpc('buzones_leer');
  let fallo = false;
  for (const b of ((B || []) as Buzon[]).filter((x) => x.user_id === a.dueno)) {
    try {
      const t = await token({ grant_type: 'refresh_token', refresh_token: b.token });
      const f = encodeURIComponent(`internetMessageId eq '${c.mensaje_id.replace(/'/g, "''")}'`);
      const j = await graph(t.access_token, `/me/messages?$filter=${f}&$top=1&$select=subject,from,toRecipients,receivedDateTime,body`);
      const m = j.value?.[0];
      if (m) return json({ asunto: m.subject, de: m.from?.emailAddress?.address, para: (m.toRecipients || []).map((y: any) => y.emailAddress?.address).filter(Boolean), recibido: m.receivedDateTime, tipo: m.body?.contentType, cuerpo: m.body?.content });
    } catch (x) { fallo = true; console.error('correo', (x as Error).message); }
  }
  return json(fallo ? { error: 'No se pudo leer el correo' } : { borrado: true });
}

type Buzon = { id: string; user_id: string; email: string; leido_en: string | null; token: string };
async function buzon(b: Buzon) {
  try {
    const t = await token({ grant_type: 'refresh_token', refresh_token: b.token });
    if (t.refresh_token && t.refresh_token !== b.token) { const { error } = await db.rpc('buzon_guardar', { p_user: b.user_id, p_email: b.email, p_token: t.refresh_token, p_por: null }); if (error) throw new Error('No se pudo renovar el permiso'); }
    // Desde 3 minutos antes de la última lectura (por si un correo se demoró), y nunca más de 30 minutos atrás
    const ini = Date.now(), d = new Date(Math.max(ini - 1800e3, b.leido_en ? new Date(b.leido_en).getTime() - 180e3 : 0)).toISOString().slice(0, 19) + 'Z';
    const L: any[] = [];
    let n = `/me/messages?$filter=${encodeURIComponent(`receivedDateTime ge ${d}`)}&$orderby=receivedDateTime desc&$top=50&$select=id,internetMessageId,subject,from,toRecipients,receivedDateTime`;
    for (let i = 0; n && i < 6; i++) { const j = await graph(t.access_token, n); L.push(...j.value); n = String(j['@odata.nextLink'] || '').replace('https://graph.microsoft.com/v1.0', ''); }
    // Solo se abre el contenido de los que interesan y no se han guardado
    const T = L.filter((m) => m.internetMessageId).map((m) => ({ m, k: clasificar(m.from?.emailAddress?.address, m.subject) })).filter((x) => x.k);
    const C = T.filter((x) => x.k!.tipo !== 'confirmado').map((x) => x.m);
    let ya = new Set<string>();
    if (C.length) { const { data } = await db.from('codigos').select('mensaje_id').eq('user_id', b.user_id).in('mensaje_id', C.map((m) => m.internetMessageId)); ya = new Set((data || []).map((x) => x.mensaje_id)); }
    let g = 0;
    for (const m of C.filter((m) => !ya.has(m.internetMessageId))) {
      const x = await graph(t.access_token, `/me/messages/${encodeURIComponent(m.id)}?$select=body`);
      const r = leer({ id: m.internetMessageId, de: m.from.emailAddress.address, para: (m.toRecipients || []).map((y: any) => y.emailAddress?.address).filter(Boolean), asunto: m.subject, recibido: m.receivedDateTime, html: x.body?.content });
      if (!r) { console.warn('sin entender', m.subject); continue; }
      const { error } = await db.rpc('codigo_registrar', { p: { ...r, user_id: b.user_id } });
      if (error) throw new Error('No se pudo guardar un código');
      g++;
    }
    // Confirmaciones de hogar, de la más vieja a la más nueva. Van después de guardar los avisos que confirman
    for (const { m } of T.filter((x) => x.k!.tipo === 'confirmado').reverse()) {
      const { error } = await db.rpc('codigo_confirmar', { p_user: b.user_id, p_correo: m.toRecipients?.[0]?.emailAddress?.address || '', p_en: m.receivedDateTime });
      if (error) throw new Error('No se pudo guardar una confirmación');
    }
    await db.from('buzones').update({ leido_en: new Date(ini).toISOString(), estado: 'conectado', error: null }).eq('id', b.id);
    return g;
  } catch (e) {
    const m = (e as Error).message;
    console.error('buzon', m);
    await db.from('buzones').update({ estado: 'error', error: m.slice(0, 200) }).eq('id', b.id);
    return -1;
  }
}

Deno.serve(async (req) => {
  const url = new URL(req.url), r = url.pathname.split('/').pop();
  if (req.method === 'OPTIONS') return new Response(null, { headers: CORS });
  if (r === 'volver' && req.method === 'GET') return await volver(url);
  if (r === 'iniciar' && req.method === 'POST') return await iniciar(req);
  if (r === 'correo' && req.method === 'POST') return await correo(req);
  if (r === 'leer' && req.method === 'POST') {
    const { data: ok } = await db.rpc('codigos_clave_ok', { k: req.headers.get('x-clave') || '' });
    if (ok !== true) return json({ error: 'No autorizado' }, 401);
    if (!listo()) return json({ falta: true });
    const { data, error } = await db.rpc('buzones_leer');
    if (error) return json({ error: 'Sin buzones' }, 500);
    return json({ leidos: await Promise.all((data as Buzon[]).map(buzon)) });
  }
  return json({ error: 'No existe' }, 404);
});
