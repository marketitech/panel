-- 28 · Contraseña inicial del portal de clientes: 6 números repetidos de a dos (por ejemplo 221144).
-- Nunca empieza en 0 y un par nunca es igual al anterior. Lo usan Crear accesos y Restablecer.
create or replace function portal_clave6() returns text language plpgsql volatile set search_path = public, extensions as $$
declare k text := ''; d int; l int := -1; b int;
begin
  while length(k) < 6 loop
    b := get_byte(gen_random_bytes(1), 0);
    if b >= 250 then continue; end if;           -- descarta para que cada número salga con la misma probabilidad
    d := b % 10;
    if d = l or (k = '' and d = 0) then continue; end if;
    k := k || d::text || d::text; l := d;
  end loop;
  return k;
end; $$;
revoke execute on function portal_clave6() from public, anon, authenticated;
