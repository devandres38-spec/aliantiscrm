# Guía de Despliegue a Producción — Aliantis CRM

Esta guía describe la forma reproducible de desplegar, actualizar y mantener Aliantis CRM en un **VPS / servidor propio con Docker** detrás de **Cloudflare** y usando **Supabase** como base de datos.

## Arquitectura

```text
Internet / Meta Webhooks
        │
   Cloudflare (DNS + SSL + WAF / Tunnel)
        │
  127.0.0.1:3000 (solo local en el VPS)
        │
  Docker Compose (docker-compose.prod.yml)
        ├── app (Next.js standalone, Node 22, non-root)
        └── cloudflared (opcional, con --profile tunnel)
        │
  Supabase (Postgres + Auth + Storage privado)
```

---

## 1. Requisitos en el VPS

- Docker Engine + Docker Compose v2 (`docker compose version`)
- `git` y `curl`
- Un proyecto de **Supabase** para producción (separado del proyecto de desarrollo `aliantiscrm-dev`)

---

## 2. Despliegue inicial (una sola vez)

1. **Clonar el repositorio en el VPS:**

   ```bash
   git clone https://github.com/devandres38-spec/aliantiscrm.git
   cd aliantiscrm
   ```

2. **Crear `.env.production`:**

   ```bash
   cp .env.production.example .env.production
   chmod 600 .env.production
   nano .env.production
   ```

   Completa todas las variables `REEMPLAZAR_*`. Para generar `ENCRYPTION_KEY` y `AUTOMATION_CRON_SECRET`:

   ```bash
   node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
   ```

   > Guarda una copia segura de `ENCRYPTION_KEY`: sin ella no se pueden descifrar los tokens de WhatsApp/IA guardados en la base de datos.

3. **Configurar migraciones automáticas en GitHub:**

   En GitHub → **Settings → Environments → `production`** (o Repository secrets), agrega:
   - `SUPABASE_ACCESS_TOKEN` (personal access token de Supabase)
   - `SUPABASE_PROJECT_REF` (ID del proyecto de producción)
   - `SUPABASE_DB_PASSWORD` (contraseña de la base de datos)

   Luego ejecuta el workflow **`Deploy Supabase Migrations`** desde la pestaña **Actions** (botón *Run workflow*) para aplicar las 72 migraciones a la BD de producción.

4. **Configurar Supabase Auth:**

   En Supabase Dashboard → **Authentication → URL Configuration**:
   - **Site URL:** `https://app.aliantiscrm.com` *(tu dominio de producción)*
   - **Redirect URLs:** `https://app.aliantiscrm.com/**`

5. **Configurar Cloudflare Tunnel (recomendado):**

   - Crea un túnel de producción en Cloudflare Zero Trust apuntando tu dominio (p. ej. `app.aliantiscrm.com`) a `http://127.0.0.1:3000`.
   - Pega el token en `CLOUDFLARED_TUNNEL_TOKEN` dentro de `.env.production` para que Docker levante `cloudflared` automáticamente junto con la app.
   - Si proteges el dominio con **Cloudflare Access**, agrega una regla de bypass para `/api/whatsapp/webhook` (para que Meta pueda entregar mensajes entrantes).

6. **Primer despliegue:**

   ```bash
   chmod +x scripts/deploy.sh
   ./scripts/deploy.sh --no-pull
   ```

   El script valida `.env.production`, compila la imagen, levanta el contenedor y verifica `GET /api/health` hasta confirmar HTTP `200`.

---

## 3. Actualizar producción

- **Código:** en el VPS ejecuta:

  ```bash
  ./scripts/deploy.sh
  ```

  Esto hace `git pull --ff-only`, respalda la imagen actual como `aliantiscrm:previous`, reconstruye, reinicia y verifica `/api/health`.

- **Base de datos:** cada `push` a `main` que modifique `supabase/migrations/**` dispara automáticamente el workflow **`Deploy Supabase Migrations`**.

---

## 4. Rollback rápido

Si una actualización falla o introduce un bug, vuelve a la imagen anterior en segundos:

```bash
./scripts/deploy.sh rollback
```

> Nota: el rollback revierte el contenedor de la aplicación, no las migraciones de BD. Haz migraciones aditivas y compatibles hacia atrás.

---

## 5. Cron para automatizaciones y flujos

El contenedor no ejecuta tareas programadas internamente. Si usas pasos de espera (*Wait*) en automatizaciones o flujos, programa dos llamadas periódicas (por ejemplo cada 1–5 minutos desde un cron del VPS o Cloudflare Worker Cron) enviando el header `x-cron-secret`:

```bash
curl -fsS -H "x-cron-secret: $AUTOMATION_CRON_SECRET" https://app.aliantiscrm.com/api/automations/cron
curl -fsS -H "x-cron-secret: $AUTOMATION_CRON_SECRET" https://app.aliantiscrm.com/api/flows/cron
```

---

## 6. Checklist operativo

- [ ] `WHATSAPP_TEMPLATES_DRY_RUN` **no** está activo en producción.
- [ ] `TRUSTED_CLIENT_IP_HEADER=cf-connecting-ip` está definido en `.env.production`.
- [ ] Los buckets `avatars`, `flow-media` y `chat-media` siguen siendo **privados** en Supabase Storage.
- [ ] `ENCRYPTION_KEY` respaldada en un gestor de contraseñas (rotación documentada en [encryption-key-rotation.md](./encryption-key-rotation.md)).
- [ ] Backups automáticos activos en Supabase.
- [ ] Monitor de uptime apuntando a `https://app.aliantiscrm.com/api/health`.
