# Frontend redesign and live verification

Verified on 9 December 2026 against the already-running Angular/Gateway/MySQL/Axon application. No backend service APIs, dependency versions, schemas, user records or service lifecycle were changed. No commits or pushes were made.

## Historical scope and current verification

The results below record the 9 December frontend milestone. Its source changes are being committed now without backdating Git history. The three scripts in `frontend/e2e/` listed here predate Gateway authentication: they do not perform the current login/Basic-authentication flow and must not be treated as ready-to-run acceptance against the secured application. No business-writing historical verifier was rerun for this commit.

Current authenticated browser verification and the latest 59-test Angular/production-build results are recorded in [the Architecture Lab guide](MICROSERVICES-ARCHITECTURE-LAB.md). Its `Verify-ArchitectureLab.ps1 -ReviewOnly` mode supports actual secured navigation and history review. That read-only review does not replace the historical full CRUD suite described below.

## Delivered interface

- Eventra light administration workspace: fixed navy navigation, indigo actions, neutral surfaces, local SVG icons and shared responsive controls.
- Dashboard: real compact KPIs, upcoming timeline, participant role chart with native hover tooltips and legend, reservation donut, reserved resource cost, weighted Feedback rating and Event portfolio.
- Events: search, All/Upcoming/Ongoing/Completed filters, date/name sorting and explicit status semantics.
- Event studio: CQRS command writes, ownership protection, bounded projection polling and recoverable pending-command state.
- Event details: registrations, assigned resources, quantities/unit prices, backend-calculated reserved cost, Feedback and a bounded, keyboard-accessible immutable domain-event timeline. Actual Axon/projection status is retrieved from Events Service; no simulated health indicators.
- Participants: directory, name/role search, role filtering, sorting, create/edit forms and archival.
- Logistics: searchable/sortable inventory, reservation filtering, precise costs, create/edit forms and archival. Assignment remains distinct from reservation.
- Accessible confirmation dialogs: cancel by default, focus containment/restoration, Escape handling and action-specific descriptions.
- Loading, empty, backend validation, rate-limit, timeout, network and pending-projection messages. Failed requests never supply fabricated successful statistics.

Business Event dates follow Africa/Tunis and inclusive end-date semantics. An ongoing Event has a start date before today and an end date today or later. The backend counts Events starting today as upcoming. Monetary displays retain the two decimal places supported by existing business contracts. Overall rating is weighted by actual per-Event Feedback counts; no reviews display an em dash.

## Functional issues corrected

| Issue | Fix and evidence |
|---|---|
| Participant/Logistics asynchronous results could leave stale views or a loading state beneath the OnPush shell | Explicit change-detection notification after each completed HTTP operation. Live browser creation, editing, filtering and archival passed. |
| Reserved costs were rounded to whole DT in several views | Two-decimal rendering. Live assigned resource cost `3 x 12.75 = 38.25`, then quantity update `4 x 12.75 = 51.00`. |
| Ongoing Events could be labeled Completed/Past or Upcoming inconsistently | Shared Tunis business-date/status helper and distinct Ongoing filter/status. Boundary and timezone unit tests. |
| Logistics failed saves could leave saving locked or hide actionable server errors | Always release saving state; preserve backend rejection inside the open dialog. Unit tests. |
| Repeated resource/Participant submissions | In-flight guards and disabled save actions. |
| Unknown Event metadata 404 could be described as legacy ownership | Legacy status is recognized only after metadata successfully loads. Unknown records block editing with the actual error. Unit and real-browser checks. |
| Accepted command metadata remained editable during pending projection | Lock the accepted fields until completion, keeping bounded polling tied to the original command. Regression test. |
| Participant table had a header/body column mismatch | Aligned directory columns and explicit identifiers. |
| Archival was described as deletion; destructive actions used browser-native dialogs | Accurate archival messages and reusable, accessible confirmation dialogs. Live cancel/removal/archive checks. |
| Error presentation did not explain rate limits, timeout uncertainty or pending projection errors consistently | Shared error formatting, preserving backend business messages and bounded-polling errors. Unit tests, actual network failure/recovery, actual 400/409 responses and live consumer 429/recovery verification. |

## Actual execution results

| Executed check | Result | Local evidence |
|---|---|---|
| Angular tests | **45 passed**, 11 files | `target/ui-redesign-tests.log` |
| Angular production build | **Passed**, initial bundle 459.94 kB | `target/ui-redesign-build.log` |
| Events backend tests | **31 passed** | `target/ui-backend-events.log` |
| Participant backend tests | **2 passed** | `target/ui-backend-participant-service.log` |
| Logistics backend tests | **4 passed** | `target/ui-backend-logistics-service.log` |
| Feedback backend tests | **7 passed** | `target/ui-backend-feedback-service.log` |
| Statistics backend tests | **4 passed** | `target/ui-backend-statistics-service.log` |
| Live browser/API workflow run | **51 assertions passed**, cleanup succeeded | `target/ui-verification-1796841396803/results.json` |
| Final read-only visual/loading review | **16 assertions passed**, no browser exceptions | `target/ui-review/results.json` |
| Real Logistics consumer rate limiting | 12 parallel GETs produced HTTP 200/429; HTTP 200 returned after the refresh window | `target/ui-live-rate-limit.json` |
| Demo initializer preview | Passed; no records/manifest written | `Initialize-DemoData.ps1 -PlanOnly` |

The Java regressions use their existing isolated test configuration, including H2 and controlled HTTP dependencies where configured. They are separate from the live workflow assertions, which used real Gateway routes, running services, MySQL-backed persistence and Axon event streams without mocked responses.

The root Maven wrapper initially attempted an unavailable download in the restricted execution environment. The tests then passed using the already-installed Maven 3.8.6 executable and existing local repository in offline mode. No dependencies were installed.

Earlier browser attempts exposed the stale asynchronous-view bug. Subsequent verification-runner issues involved waiting for coalesced rendering and an unsupported Playwright focus-inspection method; those were corrected before the final complete passing run. Partial runs are not counted as additional successful suites.

The final read-only review followed the last presentation changes (bounded newest-first history and Event editor layout). It captured all seven pages at both 1440 px and 390 px and verified actual loading under Chromium network latency emulation. Latency emulation delayed real requests; it did not provide fabricated responses.

### Live workflows covered

- CQRS browser creation of completed/upcoming Events, 202 acceptance, projection completion, browser metadata update and actual created/updated event history.
- Backend rejection of CQRS deletion, with no unsupported delete control or legacy-write fallback.
- Participant creation/editing, roles, search/filter and archival.
- Registrations, duplicate/invalid-ID rejection and removal.
- Resource create/update/reserve/unreserve/archive, assignment, conflicting second-Event assignment and detachment.
- Feedback submission, integer validation, unfinished/unregistered/duplicate rejection, actual average/count and supported deletion.
- Resource cost recalculation, dashboard reconciliation against underlying APIs, role distribution and reservation percentage.
- Event/resource search/filter/sorting, responsive layouts, confirmation cancellation and no browser runtime exceptions.
- Real network disconnection clears stale dashboard values; restoration plus Retry recovers.
- All **195 recorded browser business requests** in the successful workflow run used the Angular same-origin `/api` Gateway proxy. No direct service or monolith business request was used by the browser.

### Scope not claimed

- No running service, MySQL instance, container or volume was stopped/reset to induce failures. Live service crashes, five-second downstream timeouts and Axon outages were not newly exercised in this task; their existing backend scripts remain intact.
- HTTP 429/504/503 UI messages have unit coverage. The separate live RateLimiter check exercises the consumer API; it is not a claim that Angular rendered a live 429 or 504 business response.
- No direct SQL inspection or migration was performed. Successful live service CRUD and API reconciliation exercised existing MySQL persistence.
- There is no CQRS deletion command. Existing legacy-owned metadata cannot be updated through Axon; existing ownership rules are preserved. No legacy fixture was inserted to manufacture a deletion demonstration.
- The complete larger demo initializer was not run. Only its new preview was executed.
- Other historical Maven suites and all previous failure-injection scripts were not rerun. The fresh backend total here is **48**, not the historical project-wide 241.

## Data protection and cleanup

The workflow verifier creates identifiable records with a `UX-VERIFY-<timestamp>` prefix and writes each created identifier to its run manifest. It removes only its own Feedback, registrations and associations, then archives its own Participants/resources. It does not modify existing records, delete databases or reset volumes.

Two CQRS test Events remain intentionally: **#2 and #3**, prefix **`UX-VERIFY-1796840927396`**. They were reused during debugging to avoid repeatedly creating immutable Events. Event #2 therefore contains several genuine update events from verification. The original Event #1 was not edited. Test Participant/resource records are archived according to the backend contract, rather than physically erased.

The final successful run's cleanup actions all passed. Its screenshot dataset was captured before cleanup, so populated screenshots are evidence of that run rather than a claim that test Participants/resources are still active.

## Reproducing verification

Run from the repository root with the full application already running. The main E2E script performs writes to its own test records and leaves immutable CQRS Events; use an evaluation/test database environment.

```powershell
npm.cmd --prefix frontend test
npm.cmd --prefix frontend run build

# Real workflow test. Requires an existing Playwright installation and Edge.
node frontend/e2e/verify-running.cjs

# Read-only screenshots and latency/loading review; EVENT_ID must have CQRS history.
$env:EVENT_ID = '2'
node frontend/e2e/capture-running.cjs

# Read-only controlled request burst and recovery against the consumer.
node frontend/e2e/verify-rate-limit.cjs
```

Playwright is resolved from `PLAYWRIGHT_MODULE`, an installed `playwright` package, or the pre-existing local `target/application-browser/node_modules/playwright` used here. No new browser dependency was installed during this work. A clean checkout must supply Playwright; the ignored `target` installation is not committed.

Optional environment variables:

| Variable | Meaning |
|---|---|
| `APP_URL` | Angular origin; default `http://localhost:4200` |
| `GATEWAY_URL` | API test Gateway origin; default `http://localhost:18080` |
| `PLAYWRIGHT_MODULE` | Path/module name of an existing Playwright installation |
| `BROWSER_EXECUTABLE` | Existing Chromium/Edge executable; otherwise Edge channel |
| `E2E_OUTPUT` | Workflow evidence directory |
| `E2E_RESUME_MANIFEST` | Optional prior verifier manifest; reuses only prefix-validated, verifier-owned Event IDs |
| `EVENT_ID` | Existing CQRS Event used by read-only capture |
| `SCREENSHOT_OUTPUT` | Read-only screenshot directory; default `target/ui-review` |
| `RATE_LIMIT_OUTPUT` | Rate-limit JSON evidence path |

Do not run the main workflow verifier concurrently with another mutation/failure verifier. It intentionally paces API requests to respect existing dependency quotas. Failed/uncertain commands must be inspected using their manifest and actual history before resubmission.

## Demonstration data

The existing initializer is reused, with a new non-writing preview mode:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-DemoData.ps1 -PlanOnly
```

Its plan is two CQRS Events (completed/upcoming), four Participants covering all roles, eight registrations, two resources (reserved/available), two associations and one eligible Feedback. It uses real APIs and retains a manifest; uncertain creates are not blindly retried. Existing tracked records are reused, not overwritten.

After choosing to populate this scenario, the existing initialization command is:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-DemoData.ps1 -GatewayUrl http://127.0.0.1:18080
```

Keep the manifest with its database environment. Do not discard it and rerun as a way to reset existing data.

## Five-minute soutenance scenario

1. **Overview:** explain that every number comes from Statistics Service through Gateway. Show roles, reservation rate, precise cost and review counts.
2. **CQRS:** create an upcoming Event, observe projection completion, update its metadata, then open the newest-first stored history and inspect identifiers/payloads. Explain why deletion is unavailable.
3. **People and resources:** create a Participant, register them, create/assign a reserved resource and show quantity times unit price. Unreserve it and refresh the Event to show cost recalculation.
4. **Feedback:** open a completed Event, submit a review from a registered Participant, then show the average/count. Explain the unfinished/duplicate restrictions.
5. **Reliability:** show the actual monitored stack, run the controlled read-only rate-limit verifier, and demonstrate a clear error/retry using an intentionally disconnected browser. Do not interrupt shared services during the demonstration without preparation.

## Screenshot gallery

Populated real workflow evidence:

- [Dashboard](../target/ui-verification-1796841396803/dashboard.png)
- [Events](../target/ui-verification-1796841396803/events.png)
- [Participants](../target/ui-verification-1796841396803/participants.png)
- [Logistics](../target/ui-verification-1796841396803/logistics.png)
- [Feedback and Event details](../target/ui-verification-1796841396803/event-details.png)
- [Business rejection](../target/ui-verification-1796841396803/business-validation.png)
- [Network failure](../target/ui-verification-1796841396803/network-error.png)
- [Confirmation](../target/ui-verification-1796841396803/confirmation.png)

Final presentation captures (after cleanup), each also available with `-390` instead of `-1440`:

- [Overview](../target/ui-review/dashboard-1440.png)
- [Events](../target/ui-review/events-1440.png)
- [Participants](../target/ui-review/participants-1440.png)
- [Logistics](../target/ui-review/logistics-1440.png)
- [Event details and bounded CQRS timeline](../target/ui-review/event-details-1440.png)
- [Event creation](../target/ui-review/event-create-1440.png)
- [Event editing](../target/ui-review/event-edit-1440.png)
- [Participant form](../target/ui-review/participant-dialog.png)
- [Resource form](../target/ui-review/resource-dialog.png)
- [Actual loading state](../target/ui-review/dashboard-loading.png)
- [Unknown Event](../target/ui-review/unknown-event.png)

Evidence and screenshots live under ignored `target`; preserve/export them separately when preparing evaluation material. The runner source and this guide are repository files.

## Changed files

The inventory below is limited to this frontend improvement task; no backend Java/controller/configuration files changed.

<!-- FILE_INVENTORY -->

- [`docs/FRONTEND-VERIFICATION.md`](../docs/FRONTEND-VERIFICATION.md)
- [`frontend/e2e/capture-running.cjs`](../frontend/e2e/capture-running.cjs)
- [`frontend/e2e/verify-rate-limit.cjs`](../frontend/e2e/verify-rate-limit.cjs)
- [`frontend/e2e/verify-running.cjs`](../frontend/e2e/verify-running.cjs)
- [`frontend/src/app/app.html`](../frontend/src/app/app.html)
- [`frontend/src/app/app.scss`](../frontend/src/app/app.scss)
- [`frontend/src/app/app.ts`](../frontend/src/app/app.ts)
- [`frontend/src/app/core/api-error.spec.ts`](../frontend/src/app/core/api-error.spec.ts)
- [`frontend/src/app/core/api-error.ts`](../frontend/src/app/core/api-error.ts)
- [`frontend/src/app/core/confirmation.component.ts`](../frontend/src/app/core/confirmation.component.ts)
- [`frontend/src/app/core/confirmation.service.spec.ts`](../frontend/src/app/core/confirmation.service.spec.ts)
- [`frontend/src/app/core/confirmation.service.ts`](../frontend/src/app/core/confirmation.service.ts)
- [`frontend/src/app/core/dialog-focus.directive.ts`](../frontend/src/app/core/dialog-focus.directive.ts)
- [`frontend/src/app/core/distributed-events.service.ts`](../frontend/src/app/core/distributed-events.service.ts)
- [`frontend/src/app/core/event-status.spec.ts`](../frontend/src/app/core/event-status.spec.ts)
- [`frontend/src/app/core/event-status.ts`](../frontend/src/app/core/event-status.ts)
- [`frontend/src/app/core/icon.component.ts`](../frontend/src/app/core/icon.component.ts)
- [`frontend/src/app/features/dashboard.component.html`](../frontend/src/app/features/dashboard.component.html)
- [`frontend/src/app/features/dashboard.component.ts`](../frontend/src/app/features/dashboard.component.ts)
- [`frontend/src/app/features/event-detail.component.ts`](../frontend/src/app/features/event-detail.component.ts)
- [`frontend/src/app/features/event-editor.component.spec.ts`](../frontend/src/app/features/event-editor.component.spec.ts)
- [`frontend/src/app/features/event-editor.component.ts`](../frontend/src/app/features/event-editor.component.ts)
- [`frontend/src/app/features/event-workspace.component.html`](../frontend/src/app/features/event-workspace.component.html)
- [`frontend/src/app/features/event-workspace.component.ts`](../frontend/src/app/features/event-workspace.component.ts)
- [`frontend/src/app/features/events-list.component.ts`](../frontend/src/app/features/events-list.component.ts)
- [`frontend/src/app/features/management/app.component.html`](../frontend/src/app/features/management/app.component.html)
- [`frontend/src/app/features/management/app.component.ts`](../frontend/src/app/features/management/app.component.ts)
- [`frontend/src/app/features/management/management.css`](../frontend/src/app/features/management/management.css)
- [`frontend/src/app/pages/logistics/logistics.html`](../frontend/src/app/pages/logistics/logistics.html)
- [`frontend/src/app/pages/logistics/logistics.scss`](../frontend/src/app/pages/logistics/logistics.scss)
- [`frontend/src/app/pages/logistics/logistics.spec.ts`](../frontend/src/app/pages/logistics/logistics.spec.ts)
- [`frontend/src/app/pages/logistics/logistics.ts`](../frontend/src/app/pages/logistics/logistics.ts)
- [`frontend/src/styles.scss`](../frontend/src/styles.scss)
- [`microservices/scripts/Initialize-DemoData.ps1`](../microservices/scripts/Initialize-DemoData.ps1)
