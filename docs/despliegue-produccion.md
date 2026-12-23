# Guía de Configuración y Despliegue — Aliantis CRM

Documentación completa y reproducible para conectar **WhatsApp Business API** y desplegar, actualizar y operar **Aliantis CRM** en producción (**VPS + Docker + Cloudflare + Supabase**).

---

## Arquitectura general

```text
Internet / Meta Webhooks
        │
   Cloudflare (DNS + SSL + WAF / Zero Trust Tunnel)
        │  (Bypass Access solo en /api/whatsapp/webhook)
  127.0.0.1:3000 (solo local en el VPS)
        │
  Docker Compose (docker-compose.prod.yml)
        ├── app (Next.js standalone, Node 22, usuario no-root)
        └── cloudflared (opcional, activado con --profile tunnel)
        │
  Supabase (Postgres 17 + Auth + Storage privado)
```

### Dónde corre cada componente

| Entorno | Qué corre | Responsabilidad |
|---|---|---|
| **PC local (dev)** | `npm run dev` + `cloudflared` (`aliantis-dev-tunnel`) + `.env.local` | Desarrollo con hot-reload en `http://localhost:3000` y `https://dev.aliantiscrm.com` (Supabase `aliantiscrm-dev`). |
| **GitHub Actions** | `ci.yml`, `migrations.yml`, `deploy-migrations.yml` | Validar código (`lint`, `typecheck`, `test`, `build`), probar migraciones en Postgres limpio y aplicar migraciones a producción. |
| **VPS (producción)** | `docker-compose.prod.yml` + `./scripts/deploy.sh` + `.env.production` | Ejecutar la app compilada detrás de Cloudflare Tunnel con healthcheck y rollback. |

---

## 1. Conectar WhatsApp Business API (Dev y Producción)

### 1.1 Obtener credenciales en Meta for Developers

1. Entra a [Meta for Developers](https://developers.facebook.com/apps/) → selecciona tu app de WhatsApp Business.
2. Ve a **App Settings → Basic**.
3. Copia el **App Secret** y actualízalo en tu archivo de entorno:
   - Desarrollo: `.env.local` → `META_APP_SECRET=<tu-app-secret>`
   - Producción: `.env.production` → `META_APP_SECRET=<tu-app-secret>`
4. *(Opcional — solo si creas/editas plantillas con encabezado de imagen)* copia también el **App ID** y define `META_APP_ID=<tu-app-id>`.
5. Reinicia el servicio para cargar el nuevo secreto:
   - Desarrollo: reinicia `npm run dev`.
   - Producción: `./scripts/deploy.sh --no-pull` (o `docker compose -f docker-compose.prod.yml --env-file .env.production restart app`).

> Si usas varias WABAs bajo **diferentes** Meta Apps, `META_APP_SECRET` acepta varios valores separados por comas. Ver [multi-waba.md](./multi-waba.md).

### 1.2 Permitir el webhook en Cloudflare Zero Trust (Access)

Si tu dominio está protegido por **Cloudflare Access** (como `dev.aliantiscrm.com` o producción privada), Meta no puede pasar la pantalla de login de Access.

1. Ve a **Cloudflare Zero Trust → Access → Applications**.
2. Crea una nueva aplicación **Self-hosted**:
   - **Name:** `Aliantis CRM - WhatsApp Webhook Bypass` (o `DEV` para desarrollo)
   - **Domain:** `<tu-dominio>` (ej. `dev.aliantiscrm.com` o `app.aliantiscrm.com`)
   - **Path:** `/api/whatsapp/webhook`
3. Agrega una política:
   - **Action:** `Bypass`
   - **Include:** `Everyone`
4. Guarda la aplicación.
5. **En el túnel de Cloudflare (`Public Hostname` / `ingress`):** si el túnel tiene habilitado **Access / JWT validation** en el origen, agrega una regla para `^/api/whatsapp/webhook$` apuntando a `http://127.0.0.1:3000` **antes** de la regla general del dominio y **sin** validación de Access. De lo contrario, `cloudflared` rechazará las peticiones de Meta aunque exista el Bypass en Access.

> El endpoint `/api/whatsapp/webhook` ya valida la firma **HMAC-SHA256** de Meta usando `META_APP_SECRET`, por lo que rechaza cualquier petición no firmada por tu app.

### 1.3 Configurar el Webhook en Meta

1. En Meta for Developers → **WhatsApp → Configuration → Webhook**.
2. Define la **Callback URL**:
   - Desarrollo: `https://dev.aliantiscrm.com/api/whatsapp/webhook`
   - Producción: `https://app.aliantiscrm.com/api/whatsapp/webhook` *(reemplaza con tu dominio)*
3. Ingresa el mismo **Verify Token** que configuraste dentro del CRM en **Settings → WhatsApp**.
4. Suscríbete a los campos de webhook necesarios (como `messages` y `message_template_status_update`).
5. Si tienes problemas al guardar o recibir eventos, consulta [whatsapp-connection-troubleshooting.md](./whatsapp-connection-troubleshooting.md).

> **Importante:** deja `WHATSAPP_TEMPLATES_DRY_RUN=true` **solo** en desarrollo. En producción no debe estar activa (o debe estar en `false`).

---

## 2. Despliegue inicial a producción (VPS + Docker)

### 2.1 Requisitos

- Un VPS Linux con:
  - Docker Engine y Docker Compose v2 (`docker compose version`)
  - `git` y `curl`
- Un dominio activo en **Cloudflare** (ej. `app.aliantiscrm.com`).
- Un proyecto de **Supabase independiente** para producción (**no** reutilices `aliantiscrm-dev`).

### 2.2 Crear el proyecto de Supabase de producción

1. Crea un nuevo proyecto en Supabase (Postgres 17, región más cercana a tus usuarios).
2. Guarda estos datos de forma segura (los usarás en GitHub y en el VPS):
   - `SUPABASE_PROJECT_REF` (ID del proyecto)
   - `SUPABASE_DB_PASSWORD` (contraseña de Postgres)
   - `NEXT_PUBLIC_SUPABASE_URL` (`https://<project-ref>.supabase.co`)
   - `NEXT_PUBLIC_SUPABASE_ANON_KEY` (publishable key `sb_publishable_...` o anon key)
   - `SUPABASE_SERVICE_ROLE_KEY` (secret key `service_role`)
3. En Supabase Dashboard → **Authentication → URL Configuration**:
   - **Site URL:** `https://app.aliantiscrm.com`
   - **Redirect URLs:** `https://app.aliantiscrm.com/**`

### 2.3 Configurar GitHub Actions para migraciones

El workflow [deploy-migrations.yml](../.github/workflows/deploy-migrations.yml) aplica cada archivo de `supabase/migrations/` de forma individual mediante `supabase db push --include-all`.

1. En tu repositorio de GitHub ve a **Settings → Environments → `production`** (si no existe, créalo).
2. Agrega estos **3 Secrets**:
   - `SUPABASE_ACCESS_TOKEN` — créalo en Supabase Dashboard → **Account → Access Tokens**.
   - `SUPABASE_PROJECT_REF` — ID del proyecto de producción.
   - `SUPABASE_DB_PASSWORD` — contraseña de Postgres de producción.
3. *(Recomendado)* Activa **Required reviewers** en el Environment `production` si quieres aprobación manual antes de aplicar migraciones.
4. Ejecuta la carga inicial: ve a la pestaña **Actions → `Deploy Supabase Migrations` → Run workflow** (rama `main`).

### 2.4 Preparar el VPS y `.env.production`

1. Conéctate por SSH al VPS y clona el repositorio:

   ```bash
   git clone https://github.com/devandres38-spec/aliantiscrm.git
   cd aliantiscrm
   ```

2. Crea `.env.production` a partir de la plantilla y protege sus permisos:

   ```bash
   cp .env.production.example .env.production
   chmod 600 .env.production
   nano .env.production
   ```

3. Completa todas las variables `REEMPLAZAR_*`:
   - `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`
   - `ENCRYPTION_KEY` (generar una **nueva** exclusiva de producción):
     ```bash
     node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
     ```
   - `AUTOMATION_CRON_SECRET` (generar otra clave aleatoria de 32 bytes hex).
   - `META_APP_SECRET` (y `META_APP_ID` si usarás plantillas con imagen).
   - `NEXT_PUBLIC_SITE_URL=https://app.aliantiscrm.com`
   - `ALLOWED_INVITE_HOSTS=app.aliantiscrm.com`
   - `NEXT_PUBLIC_APP_LOCALE=es`
   - `TRUSTED_CLIENT_IP_HEADER=cf-connecting-ip`
   - `CLOUDFLARED_TUNNEL_TOKEN=<token-del-tunel-de-produccion>` *(si quieres correr `cloudflared` dentro de Docker)*.

   > Respalda `ENCRYPTION_KEY` en tu gestor de contraseñas. Sin ella no es posible descifrar los tokens de WhatsApp e IA almacenados en Supabase.

### 2.5 Configurar el túnel de producción en Cloudflare

1. En **Cloudflare Zero Trust → Networks → Tunnels**, crea un túnel de producción (ej. `aliantis-prod-tunnel`).
2. Agrega un **Public Hostname**:
   - Subdomain/Domain: `app.aliantiscrm.com`
   - Service: `http://127.0.0.1:3000`
3. Copia el **Tunnel Token** en `CLOUDFLARED_TUNNEL_TOKEN` dentro de `.env.production`.
4. Si proteges el dominio con Cloudflare Access, agrega el bypass para `/api/whatsapp/webhook` descrito en la sección 1.2.

### 2.6 Primer despliegue

```bash
chmod +x scripts/deploy.sh
./scripts/deploy.sh --no-pull
```

El script realiza automáticamente:
1. Verifica que `.env.production` exista y no tenga placeholders (`REEMPLAZAR_*` / `your-*`).
2. Detecta si `CLOUDFLARED_TUNNEL_TOKEN` está definido y activa `--profile tunnel`.
3. Compila la imagen Docker y levanta los contenedores.
4. Espera hasta 60s a que `GET http://127.0.0.1:${HOST_PORT:-3000}/api/health` responda HTTP `200`.

---

## 3. Operación y mantenimiento

### 3.1 Actualizar producción

- **Cambios de código:** en el VPS ejecuta:

  ```bash
  ./scripts/deploy.sh
  ```

  Hace `git pull --ff-only origin main`, guarda la imagen anterior como `aliantiscrm:previous`, reconstruye, reinicia y valida `/api/health`.

- **Cambios de base de datos:** cada `push` a `main` que modifique `supabase/migrations/**` dispara automáticamente **`Deploy Supabase Migrations`** en GitHub Actions.

### 3.2 Rollback rápido

Si una actualización falla o presenta un bug:

```bash
./scripts/deploy.sh rollback
```

Restaura al instante la imagen `aliantiscrm:previous` y verifica `/api/health`.

> El rollback revierte el contenedor de la app, no las migraciones de BD. Procura que las migraciones sean aditivas y compatibles hacia atrás.

### 3.3 Cron para automatizaciones y flujos

El contenedor no ejecuta tareas programadas internamente. Si usas pasos de espera (*Wait*) en automatizaciones o flujos, programa estas llamadas cada 1–5 minutos (en el crontab del VPS o en un Cloudflare Worker Cron):

```bash
curl -fsS -H "x-cron-secret: $AUTOMATION_CRON_SECRET" https://app.aliantiscrm.com/api/automations/cron
curl -fsS -H "x-cron-secret: $AUTOMATION_CRON_SECRET" https://app.aliantiscrm.com/api/flows/cron
```

### 3.4 Monitor de uptime

Apunta tu monitor (UptimeRobot, Better Stack, Cloudflare Health Checks, etc.) a:

```text
GET https://app.aliantiscrm.com/api/health
```

- `200`: `{"status":"ok","version":"...","checks":{"database":"ok"}}`
- `503`: `{"status":"degraded","checks":{"database":"unreachable"}}`

### 3.5 Rotación de claves

Para rotar `ENCRYPTION_KEY` sin perder los tokens ya cifrados en la base de datos, sigue [encryption-key-rotation.md](./encryption-key-rotation.md).

---

## 4. Checklist final antes de abrir a usuarios

- [ ] Proyecto de Supabase de producción creado y separado de `aliantiscrm-dev`.
- [ ] Secrets `SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_REF` y `SUPABASE_DB_PASSWORD` configurados en GitHub Environment `production`.
- [ ] `Deploy Supabase Migrations` ejecutado en verde (todas las migraciones aplicadas individualmente).
- [ ] **Site URL** y **Redirect URLs** de Supabase Auth apuntando al dominio de producción.
- [ ] `WHATSAPP_TEMPLATES_DRY_RUN` desactivado / ausente en `.env.production`.
- [ ] `TRUSTED_CLIENT_IP_HEADER=cf-connecting-ip` configurado en `.env.production`.
- [ ] `META_APP_SECRET` real configurado en `.env.production` (y `.env.local` en dev).
- [ ] Bypass de Cloudflare Access configurado en `/api/whatsapp/webhook`.
- [ ] Webhook de Meta apuntando a `/api/whatsapp/webhook` y suscrito a los eventos.
- [ ] Buckets `avatars`, `flow-media` y `chat-media` confirmados como **privados** en Supabase Storage.
- [ ] `ENCRYPTION_KEY` respaldada en un gestor de contraseñas.
- [ ] Backups automáticos activos en Supabase.
- [ ] Cron configurado para `/api/automations/cron` y `/api/flows/cron`.
- [ ] Monitor de uptime apuntando a `/api/health`.
