# Resume here

**State:** the first milestone works end to end and is tested in a browser. All thirteen sections exist. Work is on branch `claude/quirky-maxwell-ntfapz`; there is no pull request.

**Next step:** task 1 under "Next" in `TASKS.md`: check about 100 real websites on a network that allows it. Everything else depends on that evidence being right.

## Set up a fresh machine

```bash
service postgresql start      # PostgreSQL 16 with PostGIS; role scout / scout, databases scout_dev and scout_test
npm ci && cp .env.example .env && npm run db:migrate && npm run data:sync
npm run dev                   # and npm run dev:worker in a second terminal
```

Before committing: `npm run typecheck && npm run lint && npm run test:unit && npm run test:int && npm run build && npm run test:e2e`.

## Things that cost time once

- **Slow imports were a planner problem.** PostgreSQL has no statistics for a table that was empty a minute ago. `runImport` refreshes them as it grows, and `similar_businesses()` must keep `enable_seqscan = off`.
- **A dropped connection is not a broken website.** Behind a filtering proxy, sites look as if they refuse. `src/server/net/egress.ts` reports that as `network`, and the status stays `unknown`.
- **An async function that returns a bare `sql` fragment runs it.** Return `{ sql }`.
- **`next dev` rewrites `tsconfig.json`** when it runs with another build folder. Revert that before committing.
- **Run the type check after a build, not during it.** The build rewrites the generated types in `.next`.
- **Switch the running server after a build.** A server started before the build serves pages whose scripts no longer exist.
- **Do not put temporary files in `tests/`.** Another running test process picks them up.
- **Migrations 0004 to 0006** were adjusted before release. A database made from an earlier commit of this branch should be recreated.

- **The Docker start must be run from an empty volume to be tested.** It had two faults that only showed there: a health check that passed during first-time setup, and a database image whose GEOS was too old to build the map.
- **Gemini answers a wrong key with 400**, and bills hidden thinking that appears only in `total_tokens`.

## Limits of the build environment so far

The network allows package registries, GitHub, cloud storage and theserve.my. Other business websites, Overpass and map tile hosts are blocked, and no Google Places or search key was available. A Gemini key is saved as a network secret for this environment: set `AI_PROVIDER=gemini`, `AI_API_KEY=proxy-injected` and `NODE_USE_ENV_PROXY=1` to use it. Whatever depends on them is marked in `PROGRESS.md`.
