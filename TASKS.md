# Tasks

Highest value first. Move a finished item to `PROGRESS.md`.

## Needs the owner

1. Decide whether the GitHub repository should be private. It is public.
2. Choose a web search provider. Until then nothing can confirm automatically that a business has no website.
3. Provide an AI key, with a monthly budget, to test real model output.
4. Confirm permission to show FAMINA in messages.
5. Check the prices and durations in `src/lib/catalogue.ts`.

## Next

1. **Check real websites.** Run about 100 on an open network. Compare findings with what a person sees, and tune thresholds in `src/server/analyzer`.
2. **Search provider.** Implement the interface returned by `searchProviders()`; the rest of the flow and its labels exist.
3. **Real AI pass.** Run analysis, drafts and concept copy with a key in all languages. Read the results aloud with a native speaker.
4. **Leaving Do Not Contact** keeps the phone, email and website on the suppression list. Say so in the dialog, or offer to remove them.
5. **Phone editing.** Bulk actions, inline editing and choosing columns are desktop only.
6. **Browser tests** for map and analytics. Both have integration tests only.

7. **Sample leads in counts.** Overview and Analytics leave sample leads out; the count at the top of the pipeline includes them. Make them agree.

## Later

- Compare scores with outcomes (roadmap phase 4).
- Backups, error reporting and uptime checks for a hosted installation.
- Compress map tiles in the reverse proxy (`application/vnd.mapbox-vector-tile`).
- S3 storage. `src/server/storage` has a small interface and one disk implementation.
- Large imports: 5,000 rows take about 17 seconds in the request. Move files over 10,000 rows to a job.
- Load test with 100,000 leads in one workspace.
