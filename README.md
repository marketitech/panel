# Marketitech · Gestión

App web para gestionar usuarios, suscripciones, pagos, gastos, deudas y retiros. HTML + JS puro y Supabase (base de datos y login). No necesita build.

## 1. Supabase
1. Crea una cuenta en https://supabase.com y un proyecto nuevo.
2. En **SQL Editor** pega y ejecuta `supabase/schema.sql`.
3. En **Project Settings → API** copia la *Project URL* y la clave *anon public*.
4. Pégalas al inicio del script en `index.html` (`SUPABASE_URL`, `SUPABASE_KEY`).
5. Opcional para pruebas: en **Authentication → Providers → Email** desactiva *Confirm email*.

La clave `anon` es pública por diseño; los datos quedan protegidos por las políticas RLS del esquema. Nunca pongas la clave `service_role` en el código.

## 2. GitHub
```bash
git init && git add . && git commit -m "Primera versión"
git branch -M main
git remote add origin https://github.com/TU_USUARIO/caja.git
git push -u origin main
```
Con GitHub CLI: `gh repo create caja --private --source=. --push`

## 3. Publicar (opcional)
En el repositorio: **Settings → Pages →** rama `main`, carpeta `/ (root)`. Luego pon esa URL en Supabase, **Authentication → URL Configuration → Site URL**.

## Actualización: cuentas e importación
Si ya habías ejecutado `schema.sql`, ejecuta además `supabase/02_cuentas_e_importacion.sql` en el SQL Editor.

## Actualización: ID de cuentas, medios de pago y fechas
Ejecuta `supabase/06_id_cuentas_y_medios_pago.sql` en el SQL Editor (después de 05).

- **Cuentas:** cada cuenta tiene su propio ID (por ejemplo `S010`). "Importar" acepta el formato descargable (ID, Plataforma, Plan, Email, Contraseña…) y crea las plataformas y planes que falten.
- **Medios de pago** (Configuración): abreviatura, vencimiento, código, estado, banco, tipo, descripción, titular, nombre y número de tarjeta. También tienen "Importar".
- **Cuentas de recaudo** (Configuración): las cuentas donde pagan los clientes; se eligen al registrar un ingreso. El script crea Nequi, Bancolombia, Daviplata, Mercado Pago, BBVA y Nu.
- **Gastos:** hoja tipo Excel con consecutivo. "Añadir gasto" abre el registro en la primera fila (cuenta, monto, fecha de pago, cubre desde, días); cada campo se guarda al editarlo y el indicador de arriba avisa si se guardó o si se perdió la conexión. El gasto queda registrado al marcar su casilla. El panel "Cuentas por pagar ahora" lista las cuentas activas vencidas, salvo las marcadas "No renovar".
- **Usuarios:** el estado se calcula: activo si tiene alguna suscripción activa o por cancelar.
- **Tareas:** el botón "Tareas" de la barra superior abre el panel de alertas del equipo. Avisa 7 días antes de que haya que pagar una cuenta (según el último gasto o, si no hay, la fecha de renovación) y la alerta se quita al registrar el pago.
- **Fechas:** se pueden digitar (`5/12`, `05-12-26`, `051226`, `5 dic`, `hoy`) o elegir en el calendario.

No subas a GitHub archivos con contraseñas ni datos de tarjetas: se cargan desde "Importar" dentro de la app.


## Actualización: datos en vivo, deudas con borrador, orden y filtros

Ejecuta una vez `supabase/07_en_vivo_deudas_y_usuarios.sql` (después del 06). Sin ese script:
- los cambios de otras personas no llegan al instante (la app igual revisa al volver a la ventana y cada 2 minutos);
- Deudas no puede guardar borradores (falta la columna `registrado`);
- los usuarios se podrían eliminar por la API (en la app ya no hay botón).

Qué cambió en la app:
- **Datos en vivo**: Supabase Realtime avisa qué tabla cambió y la app la vuelve a traer sin recargar la página. No interrumpe mientras se escribe en un campo. Guardar ya no recarga toda la base, solo la tabla afectada.
- **Ingresos**: al registrar un ingreso, el "Próximo cobro" de la suscripción avanza un periodo (mensual, trimestral o anual) desde la fecha que tenía; si no tenía fecha, desde la fecha del pago. Si el usuario tiene varias suscripciones activas hay que elegir cuál.
- **Usuarios**: no se eliminan.
- **Gastos**: pestañas (Todos los gastos, Cuentas por pagar ahora, Indicadores). No se registra un gasto cuyo periodo se cruce con otro registrado de la misma cuenta (uno puede empezar el día en que termina el anterior).
- **Deudas**: tabla tipo hoja; "Agregar" abre una fila que se guarda como borrador a medida que se llena y queda en firme con "Registrar deuda".
- **Horas trabajadas**: en el menú.
- **Orden y filtros** por columna en Usuarios, Cuentas, Suscripciones, Gastos y demás tablas. En columnas numéricas el filtro acepta `>`, `<`, `>=`, `<=` e `=`.
- La ayuda de cada página está en el icono "i" junto al título.

Además:
- **Gastos**: columna Plataforma (sale de la cuenta, no se edita) con el color de cada plataforma; en la fila nueva, Enter pasa de celda en celda hasta el botón "Registrar pago". "Importar" carga gastos desde CSV o pegados desde Excel (columnas: ID de cuenta, Monto, Fecha de pago, Cubre desde, Días, Medio de pago) y ofrece el formato para descargar.
- Al entrar a Usuarios, Cuentas y Gastos el cursor queda en el filtro de documento, ID y cuenta.
- Los colores de plataforma están en la lista `PBR` de `index.html` (se reconocen por el nombre).

## Actualización: estado de las cuentas

Ejecuta una vez `supabase/08_estado_cuentas.sql` (después del 07).

- **Cuentas**: nueva columna **Estado** (activa o inactiva), junto al ID. Se cambia con triple clic en la celda. Las cuentas nuevas quedan como activas.
- **Importar cuentas**: el formato tiene una última columna, Estado (Activa o Inactiva). Si se deja vacía, la cuenta queda activa; los archivos de antes siguen sirviendo.
- Las cuentas **inactivas** no aparecen en "Cuentas por pagar ahora" ni generan tareas de pago.

## Actualización: enlace propio para cada módulo

Cada módulo (Resumen, Usuarios, Cuentas, Suscripciones, Ingresos, Gastos, Deudas, Retiros, Horas trabajadas, Configuración) tiene su propia dirección, por ejemplo `…/panel/#/cuentas` o `…/panel/#/usuarios`. Al recargar la página se queda en el mismo módulo, el enlace se puede guardar o compartir, y los botones Atrás y Adelante del navegador cambian de módulo.

## Actualización: ajustes dentro de cada módulo

Los ajustes de cada módulo ahora están dentro del mismo módulo, en una pestaña **Configuración** (arriba, junto al nombre del módulo):

- **Cuentas → Configuración** (`#/cuentas/configuracion`): plataformas y planes. Las plataformas ya no aparecen debajo de Suscripciones.
- **Ingresos → Configuración** (`#/ingresos/configuracion`): cuentas de recaudo.
- **Gastos → Configuración** (`#/gastos/configuracion`): medios de pago.
- El módulo **Configuración** queda como configuración general: equipo y permisos, con enlaces a los ajustes de cada módulo.

## Actualización: importación de cuentas, correos y estado "No aplica"

Ejecuta una vez `supabase/09_plataforma_en_cuentas_y_correos.sql` (después del 08).

- **Plataforma en cada cuenta**: nueva columna Plataforma en Cuentas. El **plan es opcional**.
- **Cuentas → Configuración → Plataformas**: cada plataforma tiene su **letra del ID** (A Paramount, C Crunchyroll, D Disney+, G Gmail, H Max, N Netflix, P Prime Video, S Spotify, U Universal, V Vix, Y YouTube) y un **tipo** (streaming o correo).
- **Cuentas → Correos**: pestaña aparte con las cuentas de plataformas de tipo correo (Gmail). Enlace `#/cuentas/correos`.
- **Estado**: Activa, Inactiva o **No aplica**.
- **Importar cuentas**:
  - Si la Plataforma está vacía, se toma de la letra del ID (o del Plan, si el plan es el nombre de una plataforma).
  - Estado: "0" y "-" se importan como No aplica; vacío queda Activa.
  - Si un ID se repite en el archivo, la segunda vez entra con sufijo `-2` (la tercera `-3`…).
  - Si el ID ya existe en la app, la cuenta se **actualiza** con los datos del archivo. Volver a importar el mismo archivo no duplica cuentas.
  - La columna Revisión se guarda tal cual viene en el archivo.

## Actualización: revisión opcional

Ejecuta una vez `supabase/10_revision_opcional.sql` (después del 09). La columna **Revisión** de Cuentas ya no se llena sola con "Pendiente": queda vacía hasta que alguien elija una opción, también al importar.

## Actualización: revisión como texto libre

Ejecuta una vez `supabase/11_revision_texto_libre.sql` (después del 10). La columna **Revisión** de Cuentas es ahora un texto libre: se escribe lo que se quiera y al importar se guarda tal cual viene en el archivo.

## Actualización: ancho y orden de columnas, botón "Ver detalles"

- **Ancho de columnas**: arrastra el borde derecho del título de una columna. Doble clic en ese borde vuelve al ancho original.
- **Orden de columnas**: arrastra el título de una columna y suéltalo sobre otra. Los títulos que agrupan varias columnas (En mora, Usuarios) se mueven juntos.
- Se guarda en el navegador de cada persona, por tabla. El botón **Restablecer columnas** (aparece encima de la tabla cuando hay cambios) vuelve al diseño original.
- **Cuentas**: el triángulo para ver los perfiles se reemplazó por un botón **Ver detalles** al final de cada fila.

## Actualización: gastos que se cruzan, con alerta

Los gastos de una misma cuenta cuyos periodos se cruzan (por ejemplo, cuando hubo un reembolso y la cuenta se volvió a pagar) **ya se pueden registrar**, pero la app avisa: muestra un mensaje al registrarlos o importarlos, y en la tabla de Gastos aparece ⚠ junto al N.º de cada gasto que se cruza con otro.

## Actualización: invitaciones con aprobación

Ejecuta `supabase/12_invitaciones_con_aprobacion.sql` en el editor SQL de Supabase.
Las invitaciones ya no se aceptan solas: la persona se registra con el correo invitado,
aparece como "Por aprobar" en Configuración → Equipo y el administrador pulsa "Aprobar acceso".
Una vez aprobada, la persona ve toda la información según su rol.

## Actualización: vistas guardadas por usuario y color de plataformas

Ejecuta `supabase/13_vistas_por_usuario.sql`. Debajo de cada tabla está "Editar vista" (orden, ancho y tamaño de letra),
"Guardar vista" y "Restablecer columnas". Las vistas se guardan por usuario en la tabla `vistas`.
En Cuentas cada cuenta muestra el color de su plataforma; se puede cambiar en Cuentas → Configuración → Plataformas.

## Actualización: gastos confirmados

Mientras se registra un gasto se guarda solo como borrador. Al pulsar **Confirmar gasto** queda en firme y desde ese momento no se puede editar ni eliminar (ni desde la app ni desde la base de datos). Archivo: `supabase/14_gastos_confirmados_bloqueados.sql` (ya aplicado).

## Actualización: vista por defecto para todo el equipo

Al editar la vista de una tabla, un administrador puede pulsar **Guardar para todos**. Esa vista se usa para cualquier persona que no haya guardado una propia; "Restablecer" vuelve a ella. Archivo: `supabase/15_vistas_del_equipo.sql` (ya aplicado).

## Actualización: importar suscripciones

En Configuración → Suscripciones se pueden importar suscripciones desde un CSV (ID de cuenta, Documento del usuario, Monto, Periodicidad, Próximo cobro, Estado). Si el usuario ya tiene una suscripción en esa cuenta, se actualiza. No requiere cambios en la base de datos.

## Actualización: Configuración → Planes

Los planes tienen ahora su propia pestaña en Configuración, con Plataforma, Plan, Versión, Perfiles, Tarifa por perfil y Tarifa por plan (ambas son precios de venta). Cada versión de un plan (por ejemplo Fantasía1) va en su propia fila. Columnas: Plataforma, Plan, Versión, Perfiles por cuenta, PVP Mes, PVP Día, Precio por perfil y Precio por perfil por día. Se añadieron las columnas `version`, `tarifa_plan`, `precio_dia` y `precio_perfil_dia` a `planes` (ya aplicado).

## Actualización: plan propio en cada suscripción

`suscripciones.plan_id` (ya aplicado): cada suscripción puede tener su propia versión de plan, siempre de la misma plataforma de la cuenta. Si no tiene, se muestra el plan de la cuenta. La importación de suscripciones acepta una 7.ª columna "Plan (versión)".

## Actualización: más columnas en Suscripciones

Columnas nuevas en `suscripciones` (ya aplicado): notas, dia_pago, perfil, perfil_id, inicio, regla_nombre, regla_asuntos, regla_destinatario, regla_estado. En la tabla también se ven Email y Contraseña de acceso (de la cuenta), Precio (monto) y Días en mora (calculado). Las columnas de la regla van agrupadas bajo "Regla".

## Actualización: descargar solo lo que cambió

La app ya no vuelve a bajar todas las tablas cada 2 minutos: la función `cambios_desde` dice qué filas cambiaron y se traen solo esas. Archivo: `supabase/53_cambios.sql` (ya aplicado). Si se crea una tabla nueva que la app carga completa (lista `TBS`), hay que ponerle también el disparador `zz_cambios` y añadirla al conteo de `cambios_desde`.
