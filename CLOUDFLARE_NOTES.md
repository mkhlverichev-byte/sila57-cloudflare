# Cloudflare Pages + D1 — короткая шпаргалка

Подробности: см. `CLOUDFLARE_DEPLOY.md`.

```bash
# 1. Подготовка
npm install
npx wrangler login

# 2. База D1
npx wrangler d1 create sila57-db
# → скопируйте database_id в wrangler.toml

# 3. Миграции
npm run cf:migrate:local    # локальная D1 (в .wrangler/state)
npm run cf:migrate:remote   # боевая D1

# 4. Локальный smoke-тест
npm run cf:dev              # http://127.0.0.1:8788

# 5. Деплой
#   Рекомендуемый путь: GitHub → Cloudflare Pages.
#   Settings → Functions → D1 bindings → DB = sila57-db.
#   Альтернатива через CLI:
npm run cf:deploy
```

Cloudflare Pages build settings:

| Поле                    | Значение                |
| ----------------------- | ----------------------- |
| Framework preset        | `None` (или `Vite`)     |
| Build command           | `npm ci && npm run build` |
| Build output directory  | `dist/public`           |
| Functions directory     | `functions`             |
| D1 binding variable     | `DB`                    |
| D1 database             | `sila57-db`             |

Эндпоинты совместимы с Render-версией:
`/api/workout-logs`, `/api/workout-logs/:id`, `/api/settings`.

Локальная разработка через Express (`npm run dev`) сохранена.
