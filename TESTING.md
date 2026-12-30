# Testing

| Command | What it proves | Needs |
| --- | --- | --- |
| `npm run typecheck` · `npm run lint` | Types and code rules | Nothing |
| `npm run test:unit` | Pure rules: search sentences, scoring, analyst guards, all message templates, contact limits, imports, dates, network guard, page classification, concepts | Nothing |
| `npm run test:int` | Real PostgreSQL and a real browser: tenant isolation, permissions, duplicates and merging, website checks on local fixture sites, message approval, schedules, clean-up | `TEST_DATABASE_URL`, Chromium |
| `npm run build && npm run test:e2e` | The first milestone, start to finish, on the production build | `E2E_DATABASE_URL`, Chromium |

Both database commands wipe their database first and refuse any whose name does not end in `test`.

## Principles

- Test a mistake that would mislead someone, leak data or contact someone. Shape and wording are not worth a test.
- Tests visit no real website. `tests/fixtures/sites.ts` serves good, outdated, parked, blocked, broken and hostile pages under made-up names that only the test's network guard knows. There is no environment variable that opens that door in production.
- The hostile page tries to reach the server's own network through images, frames, scripts, sockets, popups and redirects. The test counts what arrives: nothing may.
- Every message template (all languages, tones and channels) is checked for the sender's name, a way to say no, unsafe claims and leftover placeholders.

## By hand, before a release

1. Search in the three languages with real listings loaded.
2. Check three real websites and read the findings against what you see.
3. Read one draft per language aloud.
4. Open a concept on a real phone from its private link.
5. Use the main screens with the keyboard only.
