# Data providers

A provider implements `DiscoveryProvider` (`src/server/discovery/types.ts`): `status`, `search`, `get`, and a `policy` that the rest of the product obeys.

| Provider | Status | Cost | May store | May export |
| --- | --- | --- | --- | --- |
| Open business listings (Overture Maps) | Fully implemented, tested | Free | Yes | Yes, with credit |
| OpenStreetMap (Overpass) | Integration pending: written and tested on fixtures, never run live | Free, fair use | Yes (ODbL) | Yes, with credit |
| Google Places API (New) | Integration pending: written and tested on fixtures, needs a key | About USD 0.035 a search | Place id only | No |
| CSV and Excel import | Fully implemented, tested | Free | Yours | Yours |
| Entered by hand or URL | Fully implemented, tested | Free | Yours | Yours |
| Business websites | Fully implemented, tested | Free | Facts and screenshots | Yes |

## Overture Maps

- Release `2026-12-16.0`: 768,165 places in Malaysia, with boundaries and main roads. Reloaded with `npm run data:sync` or from Settings, about two minutes. Overture publishes monthly.
- Licences are per record (mostly CDLA-Permissive-2.0, with some Apache-2.0 and CC0). The record's own licence and source are kept with each saved lead.
- **What it is not.** It has no ratings, reviews or opening hours. Some places have closed. A missing website means the source has none, nothing more.
- The order of results prefers records the source is confident about.

## Google Places

Set `GOOGLE_PLACES_API_KEY`. Google allows results to be shown but not collected, so saving one keeps its id, plus whatever our open data knows about the same business. Nothing else from Google is written to the database. `GOOGLE_PLACES_DAILY_LIMIT` caps calls per workspace.

## OpenStreetMap

Set `OVERPASS_URL`. Use your own server or one whose rules allow your use.

## Not connected

- **A web search provider.** Without one, KODE SCOUT cannot confirm that a business has no website. It tries likely addresses, and a person can record the result of their own search. `searchProviders()` in `src/server/analyzer/find-website.ts` is the place to add one.
- **Facebook, Instagram, TikTok, Yellow Pages and similar.** They do not offer an open interface for this, and their terms forbid collecting. A person can add a link they found.

## Add a provider

1. Write a file in `src/server/discovery` that returns `Listing` objects. Leave unknown fields null.
2. Fill in `policy` from the provider's terms, not from memory.
3. Add it to `PROVIDERS`, and a parsing test with a recorded response.
