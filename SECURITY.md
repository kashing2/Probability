# Security

## What we protect

Leads and sales notes of each workspace, contact details of businesses, the server's own network, and the reputation of KODE Studio.

## Controls

| Risk | Control |
| --- | --- |
| One customer sees another's data | Row-level security under a restricted database role, composite foreign keys, a test that fails for any table without a policy |
| Stolen password database | scrypt with a random salt. Session, invitation and concept tokens are stored only as SHA-256 hashes |
| Session theft | `HttpOnly`, `SameSite=Lax`, `Secure` on https. Changing the password ends other sessions |
| Guessing passwords | Rate limits per address and per account. Same answer and same work for unknown emails |
| Cross-site requests | Same-origin check on every write, on top of `SameSite` |
| Too much power | Five roles. The server checks each request, the interface only hides |
| Requests to our own network (SSRF) | All visits go through `src/server/net`: public addresses only, ports 80 and 443 only, name resolved once and that address used, limits on time and size. The browser uses the same guard as its proxy, so redirects, frames, sockets and scripts are covered |
| Hostile websites | Separate browser context per check, no downloads, no form submission, robots.txt respected, robot checks are reported and never bypassed |
| Hostile uploads | Type and size limits, stored outside the web root under random names, served with `nosniff` and a sandbox policy. Spreadsheet exports neutralise formulas |
| Injected text from websites into AI | Page text is passed as data. Output must match a schema, cite real evidence and pass the claim checks |
| Script injection | React escaping, a content security policy, concepts rendered from our own templates in a sandboxed frame |
| Overspending | Monthly AI budget, daily Google limit, quotas per schedule. An AI model without a known price is refused |
| Contacting someone who said no | Do Not Contact blocks phone, email and domain in every path that drafts, approves, logs or plans contact |

## Website checks are ordinary visits

One home page, at three screen sizes, with an honest user agent (`KodeScout/1.0`). No logins, no form submission, no port or vulnerability scanning, no hidden paths.

## Secrets

Only in environment variables on the server. `.env` is not committed. Nothing secret reaches the browser. Settings shows whether a key is set, never the key.

## Data subject requests

Settings holds a full export and deletion of the workspace. A single lead can be deleted from its profile. Suppression entries remain after a lead is deleted, on purpose: they are what keeps a business from being contacted again.

## Before putting it on the internet

- [ ] Serve over https and set `APP_URL` to that address
- [ ] Strong database password, database not reachable from outside
- [ ] Run the worker as a normal user with `CHROMIUM_SANDBOX=true` (needs user namespaces)
- [ ] Give the worker's network no route to internal services, as a second line of defence
- [x] Backup and restore command, with one tested restore (`scripts/backup.ts`)
- [ ] Backups on a schedule, copied to another machine. They hold every lead and password hash, so store them encrypted
- [ ] Have someone outside the project review it
- [ ] Take advice on the PDPA 2010 for stored contact data and outreach

## Known gaps

- No two-factor sign-in and no password reset by email. An owner can remove a person and invite them again.
- Behind a corporate proxy, that proxy does the final name lookup, so protection against changing DNS answers is complete only on direct connections.
- Not reviewed by an outside party.

## Report a problem

Write to the workspace owner privately. Do not open a public issue.

## Behind a proxy

Sign-in limits count per visitor address. The address is taken from `X-Forwarded-For`, counted from the right, because anything further left can be made up by the visitor. Set `TRUSTED_PROXIES` to the number of proxies in front of the app (1 by default). Do not expose the app without one: then the whole header comes from the visitor, and only the limit per email address holds.

## Password links

An owner or administrator can make a link for a team member to choose a new password. It works once, for one day, and signs the person out everywhere. Only its hash is stored, and making one is written to the audit log. An administrator cannot make one for an owner, and nobody can make one for a person who also belongs to another workspace. A locked-out owner uses `npm run reset-password -- name@example.com` on the server.

## Shared concepts

Only a hash of each link is stored. Links expire, can be turned off, and stop working at once when the business is marked Do Not Contact.
