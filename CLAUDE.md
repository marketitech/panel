# Notas para quien cambie la app

- La app del equipo está en `acceso/index.html`.
- Cada vez que publiques un cambio para el usuario, agrega una entrada al inicio de `VERSIONES` (en `acceso/index.html`) con la fecha (aaaa-mm-dd), un título corto y la lista de cambios en español sencillo. Sale como notificación "Actualización" en el módulo Notificaciones.
- Actualiza también la Guía (`GUIA`) con cada cambio.
- La app descarga solo las filas que cambiaron (`supabase/53_cambios.sql`). Una tabla nueva en `TBS` necesita el disparador `zz_cambios` y su línea en el conteo de `cambios_desde`; si no, sus cambios no llegan a la pantalla.
