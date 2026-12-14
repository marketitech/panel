-- 14: un gasto confirmado (registrado = true) ya no se puede editar ni eliminar.
-- Solo los borradores (registrado = false) se pueden cambiar o borrar.
drop policy if exists "editar si no soy lector" on gastos;
create policy "editar si no soy lector" on gastos for update
  using (user_id = cuenta_id() and mi_rol() <> 'lector' and registrado = false)
  with check (user_id = cuenta_id() and mi_rol() <> 'lector');

drop policy if exists "eliminar si no soy lector" on gastos;
create policy "eliminar si no soy lector" on gastos for delete
  using (user_id = cuenta_id() and mi_rol() <> 'lector' and registrado = false);
