# Развёртывание sila57 на Render

Это пошаговое руководство по самостоятельному развёртыванию приложения
sila57 на [Render](https://render.com) с сохранением данных SQLite между
редеплоями.

Источники, на которые опирается это руководство:

- [Render — Docker on Render](https://render.com/docs/docker)
- [Render — Persistent Disks](https://render.com/docs/disks)
- [Render — Blueprint Specification](https://render.com/docs/blueprint-spec)
- [Render — Environment Variables](https://render.com/docs/configure-environment-variables)
- [Render — Custom Domains](https://render.com/docs/custom-domains)

---

## 1. Тип сервиса

Используйте **Web Service** с runtime **Docker**.

- Static Site не подходит — нужен Node.js процесс (Express + SQLite).
- Background Worker не подходит — нужен HTTP-порт.
- Free-план **не поддерживает persistent disks**, поэтому выбирайте план
  **Starter** или выше: без диска SQLite будет сбрасываться при каждом
  редеплое.

## 2. Способ сборки и запуска

В корне репозитория уже есть `Dockerfile` и `render.yaml`. Render сам
соберёт образ и запустит его.

- **Build method:** Docker (Render найдёт `./Dockerfile` автоматически).
- **Build Command:** оставьте пустым.
- **Start Command:** оставьте пустым (Dockerfile уже содержит
  `CMD ["node", "dist/index.cjs"]`).
- **Health Check Path:** `/` (отдаёт собранный SPA).

Локально проверить тот же бандл можно так:

```bash
npm ci
npm run build
DATABASE_PATH=/tmp/sila-data/data.db NODE_ENV=production PORT=5000 \
  node dist/index.cjs
```

## 3. Переменные окружения

Задаются в разделе **Environment** сервиса (или автоматически из
`render.yaml`):

| Переменная      | Значение            | Зачем                                                   |
| --------------- | ------------------- | ------------------------------------------------------- |
| `NODE_ENV`      | `production`        | Включает прод-режим Express, отключает Vite middleware. |
| `PORT`          | `5000`              | Render всё равно прокидывает свой `PORT`; 5000 — дефолт.|
| `DATABASE_PATH` | `/var/data/data.db` | Путь к SQLite-файлу на постоянном диске.                |

Секреты (если появятся) добавляйте через **Environment → Add Secret File**
или **Environment Variable** с пометкой *Secret*. Никогда не коммитьте
ключи в `render.yaml`.

## 4. Постоянный диск (Persistent Disk)

Без постоянного диска контейнер на Render эфемерен: при каждом редеплое
файловая система пересоздаётся и `data.db` теряется.

Создайте диск в настройках сервиса:

- **Name:** `sila57-data`
- **Mount Path:** `/var/data`
- **Size:** `1 GB` (минимум; SQLite + WAL + бэкапы спокойно укладываются;
  увеличить можно позже без потери данных).

После монтирования сервер запишет базу в `/var/data/data.db`, потому что
`DATABASE_PATH` указывает именно туда. Файл переживает редеплои,
рестарты и масштабирование инстанса.

> Важно: на одном Web Service с диском должен быть **ровно один
> инстанс** (`numInstances: 1`), иначе несколько процессов начнут писать
> в один SQLite-файл и испортят WAL. Если нужен горизонтальный скейл —
> мигрируйте на Postgres.

## 5. Развёртывание из GitHub

1. Залейте проект в репозиторий GitHub (приватный или публичный).
2. В Render Dashboard нажмите **New + → Blueprint**.
3. Подключите GitHub-аккаунт и выберите репозиторий.
4. Render прочитает `render.yaml`, покажет план: один Web Service
   `sila57` + диск `sila57-data` на `/var/data`. Подтвердите.
5. Дождитесь первой сборки (обычно 3–6 минут — устанавливаются native
   зависимости `better-sqlite3`).
6. Откройте выданный URL вида `https://sila57.onrender.com`.

Альтернатива без Blueprint: **New + → Web Service → Build from a
repository → Docker**, затем вручную добавьте переменные окружения и
диск из таблиц выше.

Каждый `git push` в основную ветку запускает автодеплой
(`autoDeploy: true`). Отключить можно в настройках сервиса.

## 6. Свой домен и PWA

- В **Settings → Custom Domains** добавьте свой домен, Render выдаст
  CNAME / ALIAS записи и автоматически выпустит TLS-сертификат
  Let's Encrypt.
- Приложение отдаётся целиком по HTTPS, поэтому PWA-функции
  (service worker, установка на главный экран) будут работать сразу
  после подключения домена. Если в проекте появится `manifest.webmanifest`
  или service worker — убедитесь, что они отдаются по абсолютным путям
  и с правильным `Content-Type` (Vite это делает по умолчанию).
- Render не кеширует API-ответы, но статика SPA отдаётся с
  long-cache хедерами; для обновлений после редеплоя достаточно
  hard-reload или сброса service worker.

## 7. Резервное копирование SQLite

SQLite-файл лежит на диске сервиса, и Render **не делает автоматических
бэкапов дисков** на низких тарифах. Снимайте копии сами.

Варианты:

1. **Render Shell** (Dashboard → сервис → Shell) и `sqlite3` CLI:
   ```bash
   sqlite3 /var/data/data.db ".backup '/var/data/backup-$(date +%F).db'"
   ```
   Затем `cat` файла в локальный терминал или скачайте через временный
   эндпойнт.
2. **HTTP-эндпойнт для дампа** (на ваш выбор): добавьте защищённый
   route, который отдаёт `data.db` как `application/octet-stream`,
   и периодически скачивайте его cron-задачей у себя.
3. **Внешнее хранилище**: cron внутри контейнера или внешний воркер,
   копирующий `data.db` в S3 / Backblaze B2 раз в сутки.

Перед бэкапом останавливать сервис не обязательно — `.backup` в SQLite
консистентен на лету. Но **не копируйте `data.db` обычным `cp`**, пока
сервер пишет: WAL-журнал может быть не слит. Используйте `.backup` или
`VACUUM INTO`.

## 8. Траблшутинг

### Приложение стартует, но логи пропадают / обрезаются

Render показывает только последние ~хвост логов в UI. Откройте
**Logs → Live** и/или подключите **Log Streams** (Datadog, Logtail,
Papertrail) в *Settings → Log Streams*. Старые логи без стрима
не сохраняются.

### База данных сбрасывается после редеплоя

Почти всегда означает, что диск не подключён или `DATABASE_PATH`
указывает не на `/var/data`.

Проверьте:

- В **Settings → Disks** есть диск с mount path `/var/data`.
- В **Environment** значение `DATABASE_PATH = /var/data/data.db`.
- В Shell: `ls -la /var/data` показывает `data.db`, `data.db-wal`,
  `data.db-shm` с недавним `mtime`.
- В логах при старте нет ошибки `SQLITE_CANTOPEN` — она означает, что
  каталог не существует или нет прав. Сервер пытается создать
  `/var/data` сам (`mkdirSync(..., { recursive: true })`); если он
  не смонтирован как диск, файл уйдёт в эфемерную FS и пропадёт.

### Ошибки порта (`EADDRINUSE`, `bind: address already in use`)

Render пробрасывает свой порт через переменную `PORT`. Сервер уже
читает её (`parseInt(process.env.PORT || "5000", 10)`). Не задавайте
`PORT` вручную в значениях, отличных от `5000`, и не пытайтесь
слушать несколько портов из одного процесса — Render firewall'ит всё,
кроме одного публичного порта.

### Таблицы не создаются / миграции

`server/storage.ts` выполняет `CREATE TABLE IF NOT EXISTS …` при
старте процесса. На первом запуске с новым диском таблицы создадутся
автоматически. Если этого не произошло:

- Проверьте, что процесс стартовал без ошибок (см. **Logs**).
- В Shell выполните `sqlite3 /var/data/data.db ".tables"` — должно
  показать `app_settings`, `workout_logs`.
- Для сложных миграций используйте Drizzle Kit:
  ```bash
  # локально
  DATABASE_PATH=./data.db npm run db:push
  ```
  Затем коммит миграций и редеплой. На сервере при необходимости
  можно вызвать `npm run db:push` через Render Shell, указав
  `DATABASE_PATH=/var/data/data.db`.

### Долгая первая сборка

`better-sqlite3` компилируется из исходников и тянет `python3`, `make`,
`g++`. Это нормально для cold build (3–6 минут). Последующие сборки
используют слой `npm ci` из кеша Docker и идут быстрее.

---

## Краткий чек-лист

- [ ] Репозиторий на GitHub, в нём есть `Dockerfile`, `.dockerignore`,
      `render.yaml`.
- [ ] В Render создан Web Service (runtime: Docker), план Starter+.
- [ ] Диск `sila57-data` смонтирован в `/var/data`, размер ≥ 1 GB.
- [ ] Переменные `NODE_ENV=production`, `PORT=5000`,
      `DATABASE_PATH=/var/data/data.db` заданы.
- [ ] Health check `/` отвечает 200.
- [ ] Настроен план бэкапов SQLite.
