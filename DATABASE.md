# Database

PostgreSQL 16 with PostGIS and pg_trgm. Migrations are plain SQL in `db/migrations`, applied by `npm run db:migrate` and recorded in `schema_migrations`. Never edit one that has been applied.

## Three kinds of table

| Kind | Tables | Who can read |
| --- | --- | --- |
| Identity and system | `organizations` `users` `memberships` `sessions` `invites` `password_resets` `rate_limits` `worker_heartbeats` | Server code through `system`. The tenant role cannot read password hashes |
| Shared reference | `dataset_syncs` `geo_divisions` `geo_roads` `open_places` `open_place_cells` `map_*` | Every workspace, read only |
| Tenant | everything below | Only the workspace that owns the row |

## Tenant tables

| Table | Holds |
| --- | --- |
| `businesses` | The lead: names, trade, place, contacts, website status and checks, score with its breakdown, stage, owner, tags, `is_sample`, `do_not_contact` |
| `business_sources` | Where each fact came from: provider, external id, link, licence, attribution, dates, expiry |
| `duplicate_candidates` | Pairs to review, with reasons. Decided pairs are not raised again |
| `site_analyses` | One website check: status, scores, findings, metrics |
| `concepts` `concept_links` | Website concepts and their private links. Only a hash of the link is stored |
| `files` | Screenshots, attachments, exports |
| `analyst_reports` `message_drafts` | Text with its evidence, the engine that wrote it, and approval |
| `suppressions` | Phones, emails and domains that must not be contacted |
| `deals` `activities` `follow_ups` | Money, timeline, dates |
| `saved_searches` `imports` `portfolio_projects` | Working data. `saved_searches.kind` is search, territory or view |
| `schedules` `jobs` `daily_reports` | Automation |
| `usage_events` | Calls and cost of paid services |
| `audit_logs` | Who changed what. The tenant role can add and read, not change |

## Rules

- **Isolation.** Every tenant table has `org_id`, row-level security and a grant for `scout_app`. Child rows use composite foreign keys `(org_id, business_id)`, so a row cannot point at another tenant's parent.
- **`website_status`** is `unknown`, `verified`, `not_found`, `unavailable` or `inaccessible`. A source that lists no website leaves it `unknown`.
- **Merging** keeps the losing row with `merged_into` set, so old links and imports still resolve. Lists filter on `merged_into is null`.
- **Matching keys** are derived once on write: `name_norm`, `phone_norm` (E.164), `website_domain` (registrable domain).
- **Money** is `numeric` in the workspace currency. Times are `timestamptz`. Days are calculated in the workspace time zone.

## Look inside

```sh
psql "$DATABASE_URL" -c '\d businesses'
```
