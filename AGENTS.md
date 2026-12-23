# Instrucciones para Agentes — Aliantis CRM

Fuente única de verdad para agentes de IA que trabajan en este repositorio (`CLAUDE.md` y `GEMINI.md` importan este archivo con `@AGENTS.md`).

> **Cómo mantener este archivo:** agrega nuevas reglas, decisiones o convenciones en la sección **Reglas adicionales (en evolución)** al final. Mantén el contenido conciso y sin secretos.

---

## Next.js 16 (importante)

Esta versión tiene cambios incompatibles con versiones anteriores: APIs, convenciones y estructura pueden diferir de tu entrenamiento. Antes de escribir código relacionado con Next.js, lee la guía correspondiente en `node_modules/next/dist/docs/` y respeta los avisos de deprecación (por ejemplo `middleware` → `proxy` y Edge Runtime).

*(Nota: `next.config.ts` tiene `agentRules: false`, por eso esta regla se mantiene aquí como texto propio y sin los marcadores `nextjs-agent-rules`.)*

---

## Entorno de desarrollo (referencia rápida)

Detalle completo en [docs/entorno-desarrollo.md](./docs/entorno-desarrollo.md).

- **Stack:** `wacrm` v0.8.0 (Next.js 16.4.6 App Router, React 19, TypeScript, Tailwind v4, Supabase Postgres 17 + Auth + Storage privado).
- **Local / Shell:** Windows + **PowerShell 5.1** (usar `;` en vez de `&&`; no usar `Join-String` ni `??`). Node `v26.15.1` (`engines`: `>=22.12.0`).
- **Supabase DEV:** proyecto `aliantiscrm-dev` (`mmfpjagvztqhflrftbto`, `us-east-1`, Postgres 17.12). Las **72 migraciones** (`001`–`074`) están alineadas 1:1 en `supabase_migrations.schema_migrations`. **Nunca reutilices este proyecto para producción.**
- **Cloudflare DEV:** túnel `aliantis-dev-tunnel` → `https://dev.aliantiscrm.com` → `http://127.0.0.1:3000`.
  - Token guardado **fuera del repo** en `%USERPROFILE%\.cloudflared\aliantis-dev.token`.
  - Access protege `dev.aliantiscrm.com`, con bypass en `/api/whatsapp/webhook`.
  - El ingress del túnel debe mantener `^/api/whatsapp/webhook$` **sin** `originRequest.access` antes de la regla general del dominio.
- **Comandos de arranque:**
  - Servidor: `npm run dev -- --hostname 0.0.0.0`
  - Túnel: `cloudflared tunnel run --token-file "$env:USERPROFILE\.cloudflared\aliantis-dev.token"`
  - Healthcheck: `GET http://127.0.0.1:3000/api/health`
- **Idioma de la UI:** `NEXT_PUBLIC_APP_LOCALE=es` (catálogos en `messages/`).

---

## Problemas conocidos y reglas operativas

- **`502 Bad Gateway` en `dev.aliantiscrm.com`:** `next dev` no está escuchando en `127.0.0.1:3000`.
- **Recargas en bucle en `/dashboard`:** caché `.next` de Turbopack corrupta (`/_next/hmr` emite `{"type":"restart"}`). Solución: detener `next dev`, borrar `.next` y volver a arrancarlo.
- **Callback URL de WhatsApp:** `Configuración → WhatsApp` usa `window.location.origin`. Para copiar la URL real de Meta (`https://dev.aliantiscrm.com/api/whatsapp/webhook`), ábrela desde `dev.aliantiscrm.com` (no `localhost`).
- **Verificación de Meta:** guarda primero credenciales y `Verify Token` en **Configuración → WhatsApp** del CRM antes de pulsar **Verify and save** en Meta.
- **Migraciones:** no hay script propio en `package.json`. CI las prueba en [.github/workflows/migrations.yml](./.github/workflows/migrations.yml) y producción las aplica de forma individual en [.github/workflows/deploy-migrations.yml](./.github/workflows/deploy-migrations.yml) (`supabase db push --include-all`).
- **Secretos y Git:** nunca subas `.env.local`, `.env.production`, tokens de Cloudflare Tunnel, contraseñas ni claves `service_role` / `ENCRYPTION_KEY` / `META_APP_SECRET`.

---

## Producción (VPS + Docker)

Detalle completo en [docs/despliegue-produccion.md](./docs/despliegue-produccion.md).

- No modificar `Dockerfile` ni `docker-compose.yml` originales salvo necesidad real (para facilitar actualizaciones desde upstream).
- Producción usa [docker-compose.prod.yml](./docker-compose.prod.yml), [.env.production.example](./.env.production.example) y [scripts/deploy.sh](./scripts/deploy.sh) (mantener siempre en formato **LF**).
- En producción: **no** activar `WHATSAPP_TEMPLATES_DRY_RUN`, mantener `TRUSTED_CLIENT_IP_HEADER=cf-connecting-ip`, y mantener **privados** los buckets `avatars`, `flow-media` y `chat-media` en Supabase Storage.

---

## Reglas adicionales (en evolución)

<!-- Agrega aquí nuevas instrucciones de arquitectura, estilo, negocio o flujo de trabajo conforme el proyecto crezca. -->
