-- 56 · Portal: al pedir otra cuenta no se asignan cuentas con Instrucción de pago "No pagar" (igual que Reubicar y Nueva)
-- Solo agrega esa condición a la función portal_otra_cuenta vigente (33). Si no queda cupo, la solicitud pasa al equipo, como siempre.
do $mig$
declare f text := pg_get_functiondef('public.portal_otra_cuenta(uuid,text,text)'::regprocedure);
  a text := 'and coalesce(b.estado, '''') <> ''inactiva''';
  n text := 'and coalesce(b.instr, '''') not ilike ''%no pagar%''';
begin
  if position(n in f) > 0 then return; end if;
  if (length(f) - length(replace(f, a, ''))) / length(a) <> 1 then raise exception 'portal_otra_cuenta cambió: revisar a mano'; end if;
  execute replace(f, a, a || E'\n    ' || n);
end $mig$;
