# Working on KODE SCOUT

Read this first, then `RESUME.md` for the current state and `TASKS.md` for what to do next.

## Commands

| Command | Use |
| --- | --- |
| `npm run dev` / `npm run dev:worker` | Web app / background worker. Both are needed for analyses, screenshots and exports. |
| `npm run db:migrate` | Apply `db/migrations`. Never edit an applied migration; add a new one. |
| `npm run data:sync` | Load open business listings, boundaries and roads for Malaysia (about 2 minutes). |
| `npm run typecheck` · `npm run lint` | Must be clean. |
| `npm run test:unit` · `npm run test:int` | Integration tests rebuild `TEST_DATABASE_URL` (name must end in `test`). |
| `npm run test:e2e` | Browser test of the whole first milestone. |

## Layout

- `src/lib` pure code shared by server and browser: taxonomy, scoring, normalisers, settings, types. No I/O.
- `src/server` server-only code. `src/worker` background jobs. `src/app/api` thin route handlers. `src/components` interface.
- `db/migrations` plain SQL.

## Rules that keep the product honest

1. **Tenant data goes through `withOrg(scope, sql => …)`.** It runs as a restricted role under row-level security. `system` is only for identity, the job queue, shared reference data and resolving share links. New tenant tables need `org_id`, RLS and a grant; a test fails otherwise.
2. **Never invent data.** No made-up contacts, ratings, clients, results or statistics. Missing is shown as missing. Sample records set `is_sample` and always show `<SampleBadge/>`.
3. **Observed and assumed are separate.** Findings state what was measured. Inferences live in fields named as assumptions.
4. **"No website" needs a search.** A source that lists no website leaves `website_status = 'unknown'`. Only a search or a person can set `not_found`.
5. **A score is not a probability of purchase.** Never word it that way.
6. **Nothing is sent.** Messages are drafts. There is no code path that contacts a business.
7. **Outbound requests to business websites go through `src/server/net`.** No direct `fetch` of a user- or data-supplied URL.
8. Model output is validated against a schema and treated as untrusted. Every AI feature has a rules-engine fallback that is labelled as such.

## Conventions

- API: wrap handlers with `route({ permission, body, query }, fn)` from `src/server/api.ts`. Throw `AppError` helpers for messages people should see. Write `audit(...)` in the same transaction as the change.
- Slow work (network, browser, AI) never runs inside `withOrg`. Queue it with `enqueue(kind, payload, { orgId, userId, dedupeKey })`.
- Client: `useApi(path)` to read, `api(path, { body })` to write, `useToast()` to report, `useViewer().can(permission)` to hide what would be refused.
- UI: use `src/components/ui` and `src/components/lead.tsx`. Dark only. Colours come from the tokens in `globals.css`. Purple means "primary action or current place", nothing else; status colours are for status.
- Interface text: plain, sentence case, no exclamation marks, no em dashes, no uppercase eyebrow labels. Buttons say what happens. Errors say what to do.
- The interface is in English and Chinese. Wrap every interface text in `tr('English text {0}', value)`: `useTr()` in the browser, `await getTr()` on the server. Add the Chinese to `src/lib/i18n/zh.ts`; a test fails when it is missing. Never pass text a person typed (names, titles, notes) through `tr`.
- Pages need loading, empty and error states, must work at 390 px wide, and must be usable by keyboard.
- Comments explain why, not what. Match the surrounding formatting (Prettier, 120 columns; dense JSX lines are fine).
- Tests: add a test when a mistake would mislead a user, leak data or send something. Prefer one test of real behaviour over many of shape.
