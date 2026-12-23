# Entorno de Desarrollo — Aliantis CRM (Guía para Agentes y Nuevas Sesiones)

Referencia rápida de la infraestructura de **desarrollo** ya configurada y verificada para este repositorio (`wacrm` v0.8.0 / Next.js 16.4.6 + Supabase + Cloudflare Tunnel). **No contiene secretos ni tokens.**

> Para producción (VPS + Docker + GitHub Actions), consulta [despliegue-produccion.md](./despliegue-produccion.md).

---

## 1. Resumen de recursos conectados

| Componente | Detalle |
|---|---|
| **Repositorio** | `https://github.com/devandres38-spec/aliantiscrm.git` (rama `main`) |
| **Directorio local** | `C:\Users\Admin\Desktop\Proyectos\aliantiscrm` (Windows, PowerShell 5.1) |
| **Runtime local** | Node `v26.15.1` (`engines`: `>=22.12.0`), npm `11.21.3` |
| **Supabase (DEV)** | Proyecto `aliantiscrm-dev`, ref `mmfpjagvztqhflrftbto`, región `us-east-1`, Postgres `17.12` |
| **Supabase URL** | `https://mmfpjagvztqhflrftbto.supabase.co` |
| **Migraciones aplicadas** | `72` archivos (`001_initial_schema` → `074_hide_stored_secrets`, sin `050`/`056`) alineados 1:1 en `supabase_migrations.schema_migrations` |
| **Cloudflare Zone** | `aliantiscrm.com` (activa) |
| **Cloudflare Tunnel** | `aliantis-dev-tunnel` (`694bf5e8-7308-4814-b593-67a0559358af`, config remota v4) |
| **Token del túnel** | Guardado fuera del repo en `%USERPROFILE%\.cloudflared\aliantis-dev.token` |
| **URL pública DEV** | `https://dev.aliantiscrm.com` (protegida por Cloudflare Access) |
| **URL local** | `http://localhost:3000` |
| **Healthcheck** | `GET /api/health` → `{"status":"ok","version":"0.8.0","checks":{"database":"ok"}}` |

> **Regla crítica:** nunca reutilices `aliantiscrm-dev` (`mmfpjagvztqhflrftbto`) para producción.

---

## 2. Cloudflare Tunnel y Access (DEV)

El dominio `dev.aliantiscrm.com` enruta tráfico hacia `http://127.0.0.1:3000` mediante `aliantis-dev-tunnel` con 2 reglas de ingress (versión 4):

| Orden | Hostname | Path | Servicio | Access en origen |
|---|---|---|---|---|
| 1 | `dev.aliantiscrm.com` | `^/api/whatsapp/webhook$` | `http://127.0.0.1:3000` | **No** (bypass para Meta) |
| 2 | `dev.aliantiscrm.com` | `*` | `http://127.0.0.1:3000` | **Sí** (`Aliantis CRM DEV`) |
| 3 | `*` | `*` | `http_status:404` | — |

Apps de **Cloudflare Access** activas (se eliminaron los recursos antiguos no usados de Wompi, `crm-dev` y `static`):
- `Aliantis CRM DEV` → `dev.aliantiscrm.com` (permitido para `devandres38@gmail.com`).
- `Aliantis CRM DEV - WhatsApp Webhook Bypass` → `dev.aliantiscrm.com/api/whatsapp/webhook` (`decision: bypass`, `include: everyone`).

---

## 3. Variables de entorno locales (`.env.local`, ignorado por Git)

| Variable | Estado | Uso |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | Configurada | URL de `aliantiscrm-dev` |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Configurada | Publishable key (`sb_publishable_...`) |
| `SUPABASE_SERVICE_ROLE_KEY` | Configurada | Rutas server-side, webhooks, `/api/v1`, automatizaciones |
| `ENCRYPTION_KEY` | Configurada | Clave AES-256-GCM (32 bytes hex) |
| `META_APP_SECRET` | Configurada | Validación HMAC-SHA256 de `/api/whatsapp/webhook` |
| `NEXT_PUBLIC_SITE_URL` | `https://dev.aliantiscrm.com` | URL pública de desarrollo |
| `ALLOWED_DEV_ORIGINS` | `dev.aliantiscrm.com` | Permite HMR / dev origins en Next.js 16 a través del túnel |
| `NEXT_PUBLIC_APP_LOCALE` | `es` | Idioma de la UI |
| `WHATSAPP_TEMPLATES_DRY_RUN` | `true` | Solo para desarrollo (no activar en producción) |

**Supabase Auth URL Configuration (DEV):**
- **Site URL:** `https://dev.aliantiscrm.com`
- **Redirect URLs:** `https://dev.aliantiscrm.com/**` y `http://localhost:3000/**`

---

## 4. Cómo iniciar o reiniciar desarrollo

1. **Servidor Next.js** (escucha en `0.0.0.0:3000` para aceptar conexiones desde `127.0.0.1:3000` del túnel):
   ```powershell
   npm run dev -- --hostname 0.0.0.0
   ```
2. **Túnel Cloudflare** (en otra terminal si no está corriendo):
   ```powershell
   cloudflared tunnel run --token-file "$env:USERPROFILE\.cloudflared\aliantis-dev.token"
   ```
3. **Verificación rápida:**
   ```powershell
   Invoke-RestMethod http://127.0.0.1:3000/api/health
   # Esperado: status="ok", checks.database="ok"
   ```

---

## 5. Notas y problemas conocidos ya resueltos (para no repetir trabajo)

- **Error `502 Bad Gateway` en `dev.aliantiscrm.com`:** significa que `npm run dev` no está escuchando en `127.0.0.1:3000` (el túnel sigue vivo).
- **Recargas en bucle infinito en `/dashboard`:** puede ocurrir si la caché de Turbopack en `.next` se corrompe tras un cierre brusco (`/_next/hmr` emite `{"type":"restart"}` continuamente). Solución: detener `next dev`, borrar `.next` y volver a arrancarlo.
- **`AGENTS.md` aparece como borrado al arrancar `next dev`:** `next.config.ts` tiene `agentRules: false`, lo que hace que Next.js 16 limpie el archivo. Restáuralo con `git checkout -- AGENTS.md`.
- **Callback URL en `Configuración → WhatsApp`:** la UI arma la URL desde `window.location.origin`. Ábrela desde **`https://dev.aliantiscrm.com`** (no `localhost:3000`) para ver y copiar `https://dev.aliantiscrm.com/api/whatsapp/webhook`.
- **Bypass de Access + ingress del túnel:** no basta con crear el Bypass en Cloudflare Access; la regla `^/api/whatsapp/webhook$` en el ingress del túnel debe estar **antes** de la regla general y **sin** `originRequest.access`.
- **Orden de verificación de Meta:** guarda primero las credenciales + `Verify Token` en **Configuración → WhatsApp** dentro del CRM, y después pulsa **Verify and save** en Meta for Developers.
- **No hay script de migraciones propio en `package.json`:** en local no están instalados Docker ni Supabase CLI; las migraciones del repo se gestionan en CI con [migrations.yml](../.github/workflows/migrations.yml) y hacia producción con [deploy-migrations.yml](../.github/workflows/deploy-migrations.yml).
- **Shell de Windows:** este entorno usa **PowerShell 5.1** (usar `;` en lugar de `&&`, no existe `Join-String` ni operador `??`).
- **Node 26.15.1 warning:** `experimental.turbopackPluginRuntimeStrategy = 'workerThreads'` se desactiva automáticamente y cae en `childProcesses` de forma segura.

---

## 6. Estado de validación de producción

Archivos de producción presentes y consistentes con [despliegue-produccion.md](./despliegue-produccion.md):
- [docker-compose.prod.yml](../docker-compose.prod.yml) — standalone, `127.0.0.1:${HOST_PORT:-3000}:3000`, healthcheck `/api/health`, perfil opcional `tunnel`.
- [.env.production.example](../.env.production.example) — plantilla versionada (`.env.production` y `.env.local` siguen ignorados en `.gitignore`).
- [scripts/deploy.sh](../scripts/deploy.sh) — formato LF, validaciones de `.env.production`, respaldo `aliantiscrm:previous`, espera de `/api/health` y rollback.
- [.github/workflows/deploy-migrations.yml](../.github/workflows/deploy-migrations.yml) — `supabase db push --include-all` con Environment `production` y verificación de los 3 secrets.
- Rutas verificadas en el repo: `/api/health`, `/api/automations/cron`, `/api/flows/cron`, `/api/whatsapp/webhook`.
