# Tasks

Highest value first. Move a finished item to `PROGRESS.md`.

## Needs the owner

1. Decide whether the GitHub repository should be private. It is public.
2. Create a free Tavily key. Until then nothing can confirm automatically that a business has no website.
3. Provide an AI key, with a monthly budget, to test real model output.
4. Confirm permission to show FAMINA in messages.
5. Check the prices and durations in `src/lib/catalogue.ts`.

## Next

1. **Check real websites.** Run about 100 on an open network. Compare findings with what a person sees, and tune thresholds in `src/server/analyzer`.
2. **First real searches.** With a Tavily key, run 50 businesses with a known answer and compare. `src/server/analyzer/web-search.ts` decides what counts as proof.
3. **Real AI pass.** Run analysis, drafts and concept copy with a key in all languages. Read the results aloud with a native speaker.
4. **Native reader for the Chinese interface.** The wording was written with the product and checked on screen, not by a second reader. Corrections go in `src/lib/i18n/zh.ts`.
5. **Load only the language in use.** The Chinese dictionary is sent to every browser, also for English.

## Later

- Compare scores with outcomes (roadmap phase 4).
- Schedule `npm run backup` on the hosted installation and copy the result to another machine. Error reporting and uptime checks for a hosted installation.
- Compress map tiles in the reverse proxy (`application/vnd.mapbox-vector-tile`).
- S3 storage. `src/server/storage` has a small interface and one disk implementation.
- Large imports: 5,000 rows take about 17 seconds in the request. Move files over 10,000 rows to a job.
- Load test with 100,000 leads in one workspace.
