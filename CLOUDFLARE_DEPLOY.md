# Развёртывание sila57 на Cloudflare Pages + D1

Это **второй** вариант развёртывания приложения, рассчитанный на **полностью бесплатный** managed-хостинг через Cloudflare Pages и базу данных Cloudflare D1 (SQLite-совместимая).

> Версия для Render (Express + better-sqlite3 + постоянный диск) живёт в исходном репозитории `sila57` и продолжает работать как раньше. Здесь — отдельный экземпляр под Cloudflare.

---

## 1. Чем эта версия отличается от Render-версии

| Аспект            | Render-версия (`sila57`)                          | Cloudflare-версия (`sila57-cloudflare`)                              |
| ----------------- | ------------------------------------------------- | -------------------------------------------------------------------- |
| Хостинг           | Render Web Service                                | Cloudflare Pages                                                     |
| Бэкенд            | Express + `better-sqlite3`                        | Cloudflare Pages Functions в `functions/api/...`                     |
| База данных       | SQLite-файл на persistent disk (`/var/data`)      | Cloudflare D1 (managed SQLite), привязка `DB`                        |
| Стоимость         | Free tier Render (с засыпанием)                   | Бесплатный план Cloudflare Pages + D1 (без засыпания)                |
| Локальная разраб. | `npm run dev` (Express + Vite)                    | `npm run dev` всё ещё работает; `npm run cf:dev` — Wrangler + D1     |
| Файлы             | `server/`, `server/storage.ts`, `server/routes.ts`| `functions/api/`, `migrations/0001_initial.sql`, `wrangler.toml`     |

Фронтенд, маршруты, личный контент, локали и UI **не менялись**. Те же эндпоинты:

- `GET    /api/workout-logs`
- `POST   /api/workout-logs`
- `PATCH  /api/workout-logs/:id`
- `DELETE /api/workout-logs/:id`
- `GET    /api/settings`
- `PATCH  /api/settings`

---

## 2. Что нужно иметь

1. Аккаунт **Cloudflare** (бесплатный).
2. Установленный **Node.js 20+** и **npm**.
3. **GitHub-репозиторий** с этим проектом (рекомендуемый путь развёртывания).
4. Wrangler CLI:
   ```bash
   npm install
   npx wrangler --version   # должен показать 3.x
   npx wrangler login
   ```

---

## 3. Создание базы D1

В корне проекта (`sila57-cloudflare/`) выполните:

```bash
npx wrangler d1 create sila57-db
```

Команда выведет блок с `database_id`, например:

```toml
[[d1_databases]]
binding = "DB"
database_name = "sila57-db"
database_id = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```

Откройте `wrangler.toml` и **замените** строку `database_id = "REPLACE_WITH_DATABASE_ID"` на полученный реальный `database_id`.

---

## 4. Применение миграций

Локально (создаст файл в `.wrangler/state/v3/d1`):

```bash
npm run cf:migrate:local
```

В production (на удалённую базу D1):

```bash
npm run cf:migrate:remote
```

Команды выполняют `migrations/0001_initial.sql` — создают таблицы `workout_logs` и `app_settings`, идентичные SQLite-схеме исходного проекта.

> На всякий случай функции в `functions/api/_lib.ts` ещё и сами проверяют наличие таблиц (`CREATE TABLE IF NOT EXISTS`) — но штатным способом считается миграция.

---

## 5. Локальный smoke-тест (опционально)

```bash
npm install
npm run cf:migrate:local
npm run cf:dev
```

Wrangler поднимет dev-сервер с привязкой D1, обычно на `http://127.0.0.1:8788`. Откройте его и убедитесь, что:

- лента тренировок открывается без ошибок;
- запись новой тренировки сохраняется и появляется в журнале;
- настройки расписания (A/B) сохраняются.

---

## 6. Развёртывание через GitHub + Cloudflare Pages

Рекомендуемый способ — **связать репозиторий с Pages** (CI/CD из коробки).

### 6.1 Запуш в GitHub

```bash
cd sila57-cloudflare
git init
git add .
git commit -m "Initial Cloudflare Pages + D1 version"
git branch -M main
git remote add origin https://github.com/<user>/<repo>.git
git push -u origin main
```

### 6.2 Создание Pages-проекта

1. Cloudflare Dashboard → **Workers & Pages** → **Create application** → **Pages** → **Connect to Git**.
2. Выберите репозиторий и ветку `main`.
3. Настройки сборки:
   - **Framework preset:** `None` (или `Vite`).
   - **Build command:** `npm ci && npm run build`
   - **Build output directory:** `dist/public`
   - **Root directory:** `/` (или путь к `sila57-cloudflare` если он подкаталог монорепо).
   - **Functions directory:** `functions` (определяется автоматически).
4. Нажмите **Save and Deploy**.

### 6.3 Привязка D1 к проекту Pages

После первой сборки:

1. **Workers & Pages → ваш проект → Settings → Functions → D1 database bindings**.
2. **Add binding**:
   - **Variable name:** `DB`
   - **D1 database:** `sila57-db`
3. Повторите для окружений `Production` и `Preview` (если нужно).
4. Перезапустите последнюю сборку (Deployments → Retry deployment), чтобы привязка вступила в силу.

> Привязка D1 в `wrangler.toml` нужна для CLI-команд (`wrangler pages dev`, миграции). В Cloudflare Pages **production**-привязка задаётся через Dashboard.

---

## 7. Чек-лист тестирования после деплоя

Откройте production URL вида `https://<project>.pages.dev` и проверьте:

- [ ] Главная страница загружается, русский UI на месте.
- [ ] `/api/workout-logs` отдаёт `[]` (или существующие записи).
- [ ] **Create:** добавить тренировку → она появляется в журнале.
- [ ] **Read:** перезагрузить страницу — запись сохраняется.
- [ ] **Update:** изменить запись (PATCH) — изменения применились.
- [ ] **Delete:** удалить запись — пропала и из БД, и из UI (DELETE возвращает 204).
- [ ] `/api/settings` отдаёт корректный объект (создастся автоматически).
- [ ] **Settings persistence:** переключить расписание A↔B → сохраняется после перезагрузки.

---

## 8. Бэкап и экспорт данных D1

```bash
# Полный экспорт схемы + данных:
npx wrangler d1 export sila57-db --remote --output=backup.sql

# Только данные:
npx wrangler d1 export sila57-db --remote --output=data.sql --no-schema

# Произвольный запрос:
npx wrangler d1 execute sila57-db --remote --command="SELECT COUNT(*) FROM workout_logs"
```

Файл `backup.sql` можно положить в `git`, в облако, или импортировать в локальный SQLite:

```bash
sqlite3 backup.db < backup.sql
```

Восстановление в новую D1:

```bash
npx wrangler d1 create sila57-db-restored
npx wrangler d1 execute sila57-db-restored --remote --file=backup.sql
```

> Рекомендую запускать `wrangler d1 export` хотя бы раз в неделю и хранить копию вне Cloudflare.

---

## 9. Troubleshooting

### API возвращает 500: «D1_ERROR: no such table»
Миграции не были применены к удалённой базе. Выполните:
```bash
npm run cf:migrate:remote
```

### API возвращает 500: «Cannot read properties of undefined (reading 'prepare')»
Не привязан биндинг `DB` к проекту Pages. Перейдите в **Settings → Functions → D1 bindings** и добавьте `DB → sila57-db`, затем сделайте Retry deployment.

### API возвращает 404 на `/api/...`
- Проверьте, что папка `functions/` лежит в корне проекта Pages.
- В Cloudflare Pages → Deployments → Latest deployment → раздел «Functions» должен показывать собранные функции `api/workout-logs`, `api/workout-logs/[id]`, `api/settings`.
- Если их нет — проверьте, что **Root directory** в настройках Pages указан правильно.

### Build падает, «output directory not found»
В настройках Pages должно быть `Build output directory: dist/public` (именно с `public`). Сам `npm run build` создаёт `dist/public`.

### `wrangler pages dev` не подхватывает D1
Запустите с явным флагом: `wrangler pages dev dist/public --d1=DB`. Альтернативно убедитесь, что `wrangler.toml` лежит в той же папке, откуда стартует команда.

### Ошибки CORS
Их не должно быть: фронт и Functions живут на одном origin (`<project>.pages.dev`). Если вы хостите фронт на другом домене — добавьте заголовки `Access-Control-Allow-Origin` в `functions/_middleware.ts`.

### Routing 404 при обновлении страницы вглубь приложения
Приложение использует **hash-роутинг** (`/#/...`), поэтому SPA-fallback не требуется. Если переключитесь на path-based — добавьте файл `public/_redirects` с правилом `/* /index.html 200`.

### Локальная разработка по-старому (Express)
Скрипт `npm run dev` оставлен — он по-прежнему запускает Express + better-sqlite3 для удобной локальной отладки. Cloudflare-окружение он, разумеется, не имитирует.

---

## 10. Файлы, добавленные/изменённые относительно Render-версии

- `functions/api/_lib.ts` — общие хелперы, валидация, привязка D1.
- `functions/api/workout-logs/index.ts` — `GET` + `POST /api/workout-logs`.
- `functions/api/workout-logs/[id].ts` — `PATCH` + `DELETE /api/workout-logs/:id`.
- `functions/api/settings/index.ts` — `GET` + `PATCH /api/settings`.
- `migrations/0001_initial.sql` — схема D1.
- `wrangler.toml` — конфигурация Cloudflare Pages + биндинг D1.
- `script/build.ts` — упрощён: только Vite-сборка фронта.
- `client/src/lib/queryClient.ts` — убран `__PORT_5000__` (на Cloudflare он не нужен).
- `package.json` — добавлены `cf:*` скрипты, `wrangler`, `@cloudflare/workers-types`.
- `tsconfig.json` — добавлены типы Cloudflare Workers и `functions/`.
- `CLOUDFLARE_DEPLOY.md` — этот документ.
- `CLOUDFLARE_NOTES.md` — короткая шпаргалка.
