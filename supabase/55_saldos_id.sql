-- 55 · Saldos a favor: la app envía el id de cada fila nueva (para poder reintentar sin duplicar si se cae el internet).
-- En 54 faltó permitir esa columna y la base rechazaba el saldo ("permission denied for table saldos").
grant insert (id) on public.saldos to authenticated;
