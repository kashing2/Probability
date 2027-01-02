# Progress

Last updated 31 December 2026.

- **Fully implemented**: built, and nothing in it is a stand-in.
- **Tested**: automated tests cover the behaviour that matters. "Seen" means only checked by hand in a browser.
- **Partially implemented**: the row says what is missing.
- **Integration pending**: the code is written against the provider's documentation but has never run against the real service.

| Part | Status | Checked by | Missing or unproven |
| --- | --- | --- | --- |
| Accounts, roles, tenant isolation, audit log | Fully implemented, Tested | Integration, browser | Password links are passed on by hand, because no email is sent |
| Interface in English and Simplified Chinese | Fully implemented, Tested | Unit, browser | CSV export headers, licence names and text people typed stay as they are |
| Discovery in English, Malay, Chinese | Fully implemented, Tested | Unit, browser | |
| Open listings (Overture, 768,165 places) | Fully implemented, Tested | Real load | |
| Google Places | Integration pending | Unit | No key |
| OpenStreetMap search | Integration pending | Unit | Server not reachable from the build environment |
| Web search to confirm "no website" (Tavily) | Integration pending | Unit | Written against the official client. Needs a key for a first real search |
| Lead database, import, export, duplicates | Fully implemented, Tested | Unit, integration, browser | Some editing is desktop only |
| Website check and screenshots | Fully implemented, Tested | Fixture sites, theserve.my | Hardly tried on real business sites, which the build network blocks |
| Score, confidence, configurable weights | Fully implemented, Tested | Unit, integration | Not yet compared with results |
| Business analyst, rules engine | Fully implemented, Tested | Unit, browser | |
| Message drafts, rules engine | Fully implemented, Tested | Every template by unit test | Not read by native speakers |
| AI for analysis and drafts (Gemini) | Fully implemented | Guards by test, a first live pass with gemini-3.5-flash-lite in four languages | Small sample. Not read by native speakers. Claude and other providers not run live |
| AI for concept copy | Implemented, off by default | Three live samples | The built-in copy read better than the small model's |
| One-command install, update, keys and backup on Windows | Fully implemented | The scripts, run with PowerShell 7 on Linux and checked for 5.1 compatibility | Not yet run on a Windows computer. The automatic Docker installation and the desktop icon have never run |
| Demo Studio, links, presentation | Fully implemented, Tested | Unit, integration, browser | |
| KODE FACTORY hand-off | Integration pending | Integration, against a stand-in | No real endpoint |
| Pipeline, deals, follow-ups, calendar | Fully implemented, Tested | Integration, browser | |
| Map, territories, visits | Fully implemented, Tested | Integration, seen | No browser test. Small streets need an outside map style |
| Analytics | Fully implemented, Tested | Integration, browser | |
| Backup and restore (`npm run backup`) | Fully implemented | One restore into an empty database: every table and file identical | Not scheduled. A backup also ran inside Docker; the restore did not |
| Scheduled discovery and daily report | Fully implemented, Tested | Integration, one real run | |
| Portfolio | Fully implemented, Tested | Integration, seen | |
| Docker | Fully implemented | Built and started once | Website check not run inside it |
| CI | Written | The same commands pass locally | Never run on GitHub. It runs on pull requests and `main` |
| Improving the score from results | Planned | | Needs results first |
| Billing and plans | Planned | | |

## Last full check

| Check | Result |
| --- | --- |
| Types, lint | Clean (three known warnings, no errors) |
| Unit | 130 passed |
| Integration | 84 passed |
| End to end, production build | 18 of 18 steps |
| Accessibility (axe, WCAG 2.2 AA) | No findings on the 11 main screens checked last, at 1440 and 390 px |
| `npm audit`, production packages | 0 known vulnerabilities |
