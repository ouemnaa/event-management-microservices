# University soutenance dataset

## Actual populated dataset (11 December 2026)

The running Eventra application was populated through authenticated API Gateway business APIs. No database was edited directly; no schema, volume, dependency, frontend or running service was changed. The catalog is `microservices/demo-data/university.json`; all personal names are fictional, with no real contact details.

Created **12 Events, 36 Participants, 18 resources, 172 registrations, 14 exclusive resource associations and 33 Feedback entries**. All 12 Events were created with real Axon commands; six received a meaningful programme-description and 300 TND budget revision. There are 18 new domain events in their stored histories. The six updated Events have sequences 0/1; the others retain sequence 0.

The initial anchor is **2026-12-11** in Tunis business-date semantics. On that date the new portfolio contains **6 completed, 2 ongoing and 4 upcoming** Events. Each resource row is one inventory batch, owned by at most one Event; quantities and unit prices are illustrative event-hire allocations in TND, not supplier quotations or automatically multiplied by event duration. Event budgets and reserved logistics costs are distinct backend concepts.

| ID in this application | Event | Dates | Budget (TND) | Registrations | Feedback | Axon entries |
|---:|---|---|---:|---:|---:|---:|
| 10 | FST Hackathon | 2026-10-12 to 2026-10-14 | 8,500.00 | 24 | 8 | 2 |
| 11 | AI & Machine Learning Conference | 2026-10-27 to 2026-10-28 | 6,200.00 | 18 | 6 | 2 |
| 12 | Cybersecurity Workshop | 2026-11-11 to 2026-11-12 | 3,400.00 | 12 | 5 | 2 |
| 13 | Competitive Programming Contest | 2026-11-20 to 2026-11-20 | 2,100.00 | 20 | 7 | 1 |
| 14 | Engineering Career Fair | 2026-11-27 to 2026-11-28 | 7,200.00 | 15 | 4 | 1 |
| 15 | Software Architecture Conference | 2026-12-04 to 2026-12-05 | 4,800.00 | 9 | 3 | 1 |
| 16 | Cloud Computing Bootcamp | 2026-12-09 to 2026-12-12 | 5,600.00 | 16 | 0 | 2 |
| 17 | Student Research & Innovation Forum | 2026-12-10 to 2026-12-13 | 3,900.00 | 11 | 0 | 1 |
| 18 | DevOps & Observability Summit | 2026-12-16 to 2026-12-17 | 6,400.00 | 19 | 0 | 2 |
| 19 | Robotics & Embedded Systems Lab | 2026-12-23 to 2026-12-24 | 3,600.00 | 8 | 0 | 1 |
| 20 | Data Engineering & Analytics Day | 2026-12-31 to 2026-12-31 | 3,200.00 | 14 | 0 | 2 |
| 21 | Green Tech & Entrepreneurship Forum | 2027-01-12 to 2027-01-13 | 4,500.00 | 6 | 0 | 1 |

Participant roles: **20 INVITE, 8 ORGANISATEUR, 6 ANIMATEUR and 2 SERVEUR**. Registrations vary from 6 to 24 per Event, with organiser/animator/steward coverage and repeat attendance. Feedback is only from registered participants of the six completed Events, with integer ratings from 2 to 5 and comments on content, organisation and delivery.

Resources include laptops, projectors, auditorium chairs, workshop tables, wireless microphones, managed switches, access points, two rooms, display screens, extension/patch cables, charging stations, speakers, poster stands and whiteboards. **10 reserved / 8 unreserved; 14 assigned / 4 unassigned**. Three unassigned resources are unreserved; one reserved but unassigned cable batch deliberately demonstrates the backend's global-cost semantics. All 18 remain active and valid for read-based Architecture Lab prerequisites.

## What Eventra now displays

The nine pre-existing Events were preserved, so the application has **21 Events in total**, not just the new 12. At verification, global data is **12 completed / 2 ongoing / 7 upcoming**, **36 active Participants**, **18 active resources**, **33 Feedback entries** and a weighted rating of **3.7576/5** (UI 3.76). Eleven older inactive Participants remain stored and excluded from active statistics.

Reservation rate is **55.5556%** (UI 55.6%). Global reserved logistics cost is **3,125.00 TND**, including the reserved unassigned 150.00 TND cable batch. Summed assigned reserved cost is **2,975.00 TND**. FST Hackathon (#10 here) demonstrates **24 registrations, 3 reserved assigned batches, 1,755.00 TND reserved cost, 8 reviews and two Axon history entries**. These values were independently recomputed from owning API records and reconciled with Statistics Service and the UI.

To focus on the new portfolio without deleting older technical/test Events, search **FST demonstration** in Events. Original numeric IDs and all original histories remain intact.

## Reproducible commands

Use the existing entry point from the repository root:

```powershell
# Preview: no credential loading, API requests or manifest writes.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-DemoData.ps1 -Dataset University -PlanOnly

# Populate, or safely reuse the same tracked dataset.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-DemoData.ps1 -Dataset University

# Read-only API reconciliation plus actual authenticated browser checks.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-DemoData.ps1 -Dataset University -VerifyOnly -Browser

# Isolated safety tests (standard library; no service or data operations).
python microservices/scripts/test_university_demo.py
```

Without `-Dataset University`, the original minimal scenario/preview is preserved. The new default manifest is `.application/university-demo/manifest.json`; do not delete it to rerun the seed. The verification report and browser screenshots live beside it. The manifest contains local baseline business data for preservation checks and is ignored by Git. Credentials use the existing Windows-encrypted Gateway bundle or process environment, are scoped/restored by the wrapper and are never written into the manifest, arguments, logs or reports.

Optional `-GatewayUrl` supports the actual loopback Gateway; `APP_URL` controls the browser frontend URL. `-Manifest` selects a deliberate local tracking file. `-AnchorDate yyyy-MM-dd` applies only on the first run. Dates are thereafter frozen: future reruns do not silently change calendars or append updates. Statuses evolve naturally with real business dates. Preserve the original manifest; missing-manifest identity collisions fail rather than adopting existing people/events or creating duplicates. No automatic rollback or cleanup deletes seeded business records.

## Idempotency and safety

A named manifest mutex prevents concurrent wrapper runs. Each create/update intent is atomically saved before its HTTP write. Confirmed IDs are reused. Uncertain commands are never blindly retried: unique new Participant/resource identities or actual Axon history may reconcile committed outcomes; unresolved outcomes stop for operator review. Registrations, assignments and Feedback are read and matched before any create. Changed/missing tracked records fail verification rather than silently overwriting or repairing user edits. Seed updates apply only to newly journalled CQRS identities. A changed catalog or anchor is rejected by the existing manifest.

The full seeder was actually executed twice: the second run made **zero business writes**, with an identical canonical data/history/statistics fingerprint:

`1bdac67c059d83ae154d2e5fca2a33afb8f27af5bdf1e9504844cb7346a4c5b4`

The baseline API checks retained all nine pre-existing Event metadata records, histories, links and Feedback, plus the existing Participants and accessible active resources. Archived Logistics are not exposed by the business list API; the seeder never writes their old IDs. No direct SQL was used to inspect or bypass that boundary.

## Executed verification

- **9 isolated seeder safety tests passed**, covering shape/date coverage, eligibility, reservation versus assignment, frozen provenance and ambiguous-write/association recovery.
- **191 actual API assertions passed**, including owning data, all new histories/projections, original hashes, exact role/registration/resource/Feedback values, per-Event and global statistics.
- **19 actual Edge/Playwright checks passed**: dashboard values, weighted rating, search and all date filters, CQRS history, Feedback, Event costs, Participant/role filters, resource search/reservation filters and same-origin Gateway communication.
- Real Architecture Lab **Feign and load balancing both PASSED**, with active resources and successful restoration checks. The previously missing resource prerequisite is resolved; no active resources were archived after this run. Disruptive fault scenarios were not rerun or claimed freshly passed.
- Final actual health: **20/20 nodes UP**, **10/10 Prometheus targets UP**, recovery enabled. No application stop/restart was requested or performed.

The first post-seed verification exposed a verifier schema assumption (`active` versus Logistics `archived`), and the first browser review used a non-unique review-count locator. Both verification bugs were corrected without modifying application code or recreating business records. Earlier failed logs remain separate. Backend/Angular code did not change; their historical test totals are not presented as fresh runs here.

[Machine-readable evidence](evidence/university-demo-20261211.json), [dashboard](evidence/university-demo-20261211/dashboard.png), [completed Event/history/Feedback](evidence/university-demo-20261211/completed-event-history-feedback.png), [resource-ready Architecture Lab](evidence/university-demo-20261211/architecture-lab-ready.png).

## Short demonstration

1. Open Overview: explain 21 total Events versus the 12 newly seeded records, uneven roles, 55.6% reservation and the weighted 3.76 rating.
2. Search Events for FST demonstration; switch Completed/Ongoing/Upcoming to show the date semantics.
3. Open FST Hackathon: show 24 registered fictional people, reserved batch calculations, varied Feedback and the 8,200 to 8,500 TND Axon budget revision.
4. Open Logistics: compare reservation with assignment, and show spare laptops/projector/whiteboards that remain active and unassigned.
5. In Architecture Lab, run Feign and load balancing, then inspect the actual per-instance chart. Confirm any disruptive scenario separately during a quiet window.

## Ticket and remaining boundaries

KAN-29 tracks the wider final acceptance/demonstration milestone. This dataset and its rerun/browser evidence are added to it; this task does not independently repeat its broader security, persistence and crash-recovery acceptance on a new frozen revision. Those remain separately recorded milestone evidence. No push is performed.

All dates and numeric IDs above describe this actual execution; fresh databases allocate different IDs. The script discovers and tracks returned IDs. Do not edit immutable CQRS history, clone the manifest onto a different database, or reset data to refresh dates. Future intentional dataset revisions need an explicit plan because the seeder will preserve the existing catalog and records.
