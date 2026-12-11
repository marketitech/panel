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
