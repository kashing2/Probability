# KODE SCOUT

Finds local businesses whose online presence could be better, shows the evidence, and helps a small studio win the work: discovery, website checks, an explained score, private website concepts, message drafts and a sales pipeline. Built for KODE Studio in Malaysia.

It never contacts anyone. Messages are drafts that a person approves and sends from their own app.

## Start on Windows

Open PowerShell and run this. It installs Docker Desktop when it is missing, puts KODE SCOUT in your user folder with a desktop icon, asks for the optional keys and starts. Run it again to update.

```powershell
irm https://raw.githubusercontent.com/kashing2/Probability/claude/quirky-maxwell-ntfapz/scripts/windows/install.ps1 | iex
```

In that folder, `keys-windows.bat` changes the keys and `backup-windows.bat` saves the database and files to `backups`.

## Start with Docker

```bash
docker compose up --build
```

Open http://localhost:3000 and create the first account. Sign-up closes after that; invite others in Settings, Team.
Then open Settings, Data sources and AI, and press **Update now** to load Malaysia's open business listings (about 2 minutes, needs internet).

## Start without Docker

Needs Node 22 and PostgreSQL 16 with PostGIS (GEOS 3.12 or newer, for the map).

```bash
cp .env.example .env          # set DATABASE_URL
npm install && npx playwright install chromium
npm run db:migrate
npm run dev                   # web app, http://localhost:3000
npm run dev:worker            # in a second terminal: website checks, screenshots, schedules, exports
npm run data:sync             # optional: load the open listings from the command line
```

For production, use `npm run build`, then `npm start` and `npm run worker`.

`npm run seed:sample` adds ten labelled sample leads to try things on. `npm run seed:sample -- --remove` takes them out.

## Back up and restore

```bash
npm run backup                                   # database and files, in var/backups; keeps the newest 14
npm run backup -- --restore=var/backups/<time>   # into an empty database and an empty STORAGE_DIR
npm run data:sync                                # after a restore: open listings and the map are not in the backup
```

It needs `pg_dump` and `pg_restore`. The worker image has them.

## Language

The interface is in English and Simplified Chinese. Switch at the bottom of the menu, or in Settings under Your account. A first visit follows the browser.

## Optional keys

All in `.env`, explained in `.env.example`. Without them the product still works, and says what is missing.

| Key | Adds |
| --- | --- |
| `AI_PROVIDER`, `AI_API_KEY`, `AI_MODEL` | Richer analysis and drafts (`gemini`, `anthropic` or any OpenAI-compatible service). Concept copy only when switched on in Settings. Otherwise the built-in rules write them, labelled as such. |
| `GOOGLE_PLACES_API_KEY` | Live Google results with ratings. Billed by Google, and may not be stored. |
| `TAVILY_API_KEY` | Web search that confirms whether a business has a website. 1,000 searches a month are free. |
| `OVERPASS_URL` | Live OpenStreetMap search. |
| `MAP_STYLE_URL` | Street-level map background. |
| `KODE_FACTORY_URL`, `KODE_FACTORY_SECRET` | Hand a concept over to KODE FACTORY. |

## Documents

[PRODUCT](PRODUCT.md) · [ARCHITECTURE](ARCHITECTURE.md) · [DATABASE](DATABASE.md) · [DATA_PROVIDERS](DATA_PROVIDERS.md) · [SECURITY](SECURITY.md) · [TESTING](TESTING.md) · [ROADMAP](ROADMAP.md) · [TASKS](TASKS.md) · [PROGRESS](PROGRESS.md) · [RESUME](RESUME.md) · [AGENTS](AGENTS.md)
