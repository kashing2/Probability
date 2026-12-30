# Architecture

One TypeScript codebase, two processes, one database.

```
Browser ──► web (Next.js: pages + /api) ──► PostgreSQL 16 + PostGIS
                                              ▲   │  jobs table, LISTEN/NOTIFY
                                              │   ▼
                         worker (same code, Playwright Chromium)
                            │
                            └─► egress guard ─► public websites
```

- **web** answers requests. Anything slow is written to the `jobs` table.
- **worker** claims jobs with `FOR UPDATE SKIP LOCKED`. Run as many as you like. A dead worker's jobs go back to the queue after three minutes.
- **storage** holds screenshots, attachments and exports on a disk shared by both. `src/server/storage.ts` is the only file that knows this.

## Code

| Path | Holds |
| --- | --- |
| `src/lib` | Pure logic used by server and browser: taxonomy, query parser, scoring, analyst rules, message templates, concepts, dates. No I/O, so it is tested directly |
| `src/server` | Database access, authentication, discovery providers, website analyser, AI gateway, CRM, concepts |
| `src/server/net` | The only way out to business websites |
| `src/worker` | Queue runner, scheduler, one handler per job kind |
| `src/app/api` | Thin routes: permission, validation, call |
| `src/components` | Interface |
| `db/migrations` | Plain SQL, applied once, in order |

## A request

`route({ permission, body, query }, fn)` checks the origin, the session, the role and the rate limit, validates input with zod, and turns errors into messages people can act on. Work on tenant data happens in `withOrg(scope, …)`: one transaction, running as the restricted role `scout_app`, with row-level security on every tenant table.

## Main decisions

**1. TypeScript throughout instead of a Python API.** The brief recommended FastAPI. Scoring, parsing and message rules are needed in the browser and on the server, and the analyser is Playwright, which is native to Node. One language means one set of types and one place for each rule. If a Python-only model is ever needed, it can be another worker reading the same `jobs` table.

**2. PostgreSQL as queue, rate limiter and geo-engine instead of adding Redis.** A job is queued in the same transaction as the change that caused it, so neither can exist alone. Volume is thousands of jobs a day, far below where this stops working. `src/server/queue.ts` is the seam if that changes.

**3. Row-level security with a restricted role.** A forgotten `where org_id =` returns nothing instead of another customer's data. A test fails if a tenant table lacks a policy.

**4. Open data loaded into our own database instead of paid search per query.** 768,165 Malaysian listings (Overture Maps) cost nothing to search, may be stored and exported, and answer in milliseconds. Google Places is an optional extra whose terms forbid storing results, which the code respects.

**5. Rules first, model second.** Every AI feature has a rules-engine version that works without a key and is labelled as such. Model output is checked against the evidence, and text that invents a figure or a source is dropped.

**6. All visits to websites pass one guard.** The browser uses it as its proxy, so redirects, frames and scripts cannot reach a private address either. See SECURITY.md.

**7. Website concepts are our own templates filled with checked content.** Not free-form HTML from a model. They cannot contain scripts, they always carry the unofficial label, and they look designed.

**8. The map draws from our own tables.** No tile provider, no key, works offline.

## Limits known today

- The rate limiter is a fixed window in PostgreSQL. Fine for a team, not for public traffic at scale.
- Files are on local disk. Several web servers on different machines need shared storage or an S3 driver.
- Listings are shared by all workspaces of an installation and refreshed as a whole.
