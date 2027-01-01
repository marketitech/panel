// Entiende un correo: de qué plataforma es, qué pide, de qué perfil, y su código o enlace. Sin red ni base de datos, para poder probarlo aparte.
const DE = [
  ['Netflix', /@(account\.|mailer\.|members\.)?netflix\.com$/i],
  ['HBO', /@(alerts|marketing|mail|service)?\.?hbomax\.com$/i],
  ['Disney', /@([a-z0-9-]+\.)*disneyplus\.com$/i],
];
const sin = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();

// Por el remitente y el asunto: qué correo es, o null si no interesa (confirmaciones, pagos, avisos de ingreso…)
export function clasificar(de, asunto) {
  const P = DE.find(([, r]) => r.test(String(de || '').trim()));
  if (!P) return null;
  const a = sin(asunto), p = P[0];
  if (p === 'Netflix') {
    // Netflix avisa que el hogar quedó confirmado: no trae código, solo cierra el aviso que lo pidió
    if (/^(confirmacion|confirmation|confirmed)/.test(a)) return /(hogar|household)/.test(a) && /confirm(ado|ed)/.test(a) ? { plataforma: p, tipo: 'confirmado' } : null;
    if (/hogar|household/.test(a)) return { plataforma: p, tipo: 'hogar' };
    if (/acceso temporal|temporary access/.test(a)) return { plataforma: p, tipo: 'temporal' };
    if (/codigo de inicio de sesion|sign-?in code|log-?in code/.test(a)) return { plataforma: p, tipo: 'ingreso', solo_equipo: true };
    if (/codigo de verificacion|verification code|este codigo (vence|caduca)|this code expires/.test(a)) return { plataforma: p, tipo: 'verificacion', solo_equipo: true };
    if (/(restablec|cambi|reset|change).*(contrasena|password)/.test(a)) return { plataforma: p, tipo: 'contrasena', solo_equipo: true };
    return null;
  }
  if (p === 'HBO' && /codigo de un solo uso|one-time.*code|codigo de verificacion de cuenta|account verification code/.test(a)) return { plataforma: p, tipo: 'codigo' };
  if (p === 'Disney' && /codigo de acceso unico|one-time passcode/.test(a)) return { plataforma: p, tipo: 'codigo' };
  return null;
}

const ENT = { nbsp: ' ', amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", aacute: 'á', eacute: 'é', iacute: 'í', oacute: 'ó', uacute: 'ú', ntilde: 'ñ', Ntilde: 'Ñ', uuml: 'ü' };
const ent = (s) => s.replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16))).replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(+d)).replace(/&([a-z]+);/gi, (m, n) => ENT[n] ?? m);
// Cada párrafo o celda queda en su propio renglón; las negritas y enlaces siguen en el mismo
export function renglones(html) {
  return ent(String(html || '').replace(/<(style|script)[\s\S]*?<\/\1>/gi, ' ').replace(/[\r\n]+/g, ' ').replace(/<\/?(p|div|td|tr|table|tbody|h\d|br|li|ul)\b[^>]*>/gi, '\n').replace(/<[^>]+>/g, ''))
    .split('\n').map((x) => x.replace(/[\u00ad\u034f\u200b-\u200f\u2007\ufeff]/g, '').replace(/\s+/g, ' ').trim()).filter(Boolean);
}

// El enlace del botón: solo se acepta la página exacta de Netflix, nunca los de contraseña o cerrar sesión
const RUTA = { hogar: '/account/update-primary-location', temporal: '/account/travel/verify' };
function boton(html, tipo) {
  for (const m of String(html || '').matchAll(/href\s*=\s*"([^"]+)"/gi)) {
    let u;
    try { u = new URL(ent(m[1])); } catch { continue; }
    if (u.protocol === 'https:' && u.hostname === 'www.netflix.com' && !u.username && u.pathname === RUTA[tipo]) return u.href;
  }
  return null;
}

const PED = [
  /^solicitud de (.+?),? (?:enviada )?desde:? (.+?),? (?:el|a las?) .+$/i,
  /^(.+?) ha enviado una solicitud desde (?:el dispositivo )?(.+?) a las? .+$/i,
  /^requested by (.+?) from:? (.+?) (?:at|on) .+$/i,
];

// m: {id, de, para:[correos], asunto, recibido, html}. Devuelve lo que se guarda, o null
export function leer(m) {
  const c = clasificar(m.de, m.asunto);
  if (!c || c.tipo === 'confirmado') return null;
  const R = renglones(m.html), txt = R.join(' '), t0 = new Date(m.recibido).getTime();
  const min = +(sin(txt).match(/(\d{1,2}) (?:minutos|minutes)/) || [])[1] || 15;
  const o = { ...c, solo_equipo: !!c.solo_equipo, mensaje_id: m.id, correo: m.para[0] || '', recibido_en: new Date(t0).toISOString(), vence_en: new Date(t0 + Math.min(min, 60) * 60000).toISOString(), perfil: null, dispositivo: null, codigo: null, enlace: null };
  if (c.tipo === 'hogar' || c.tipo === 'temporal') {
    o.enlace = boton(m.html, c.tipo);
    if (!o.enlace) return null;
    for (const r of R) { const x = PED.map((p) => r.match(p)).find(Boolean); if (x) { o.perfil = x[1].slice(0, 80); o.dispositivo = x[2].slice(0, 80); break; } }
  } else if (c.tipo !== 'contrasena') {
    o.codigo = (R.map((r) => r.replace(/ /g, '')).find((r) => /^\d{4,8}$/.test(r))) || null;
    if (!o.codigo && c.tipo === 'codigo') return null;
  }
  return o;
}
