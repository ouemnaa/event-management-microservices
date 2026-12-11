# Distributed application guide

## Gateway sign-in and API documentation

Business requests now require the locally configured Gateway operator account. Before first startup run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-GatewayCredentials.ps1` (or `-Generate` for a random local account). The ignored Windows-encrypted bundle is reused by the launcher and verification scripts. To view a generated account privately, run `View-GatewayCredentials.ps1` locally; never paste credentials into logs or Git.

Sign in at `http://127.0.0.1:4200`. Refreshing clears the browser's memory-only credentials. Central authenticated, read-only Swagger: `http://127.0.0.1:18080/swagger-ui/index.html`. API write clients need both Basic authentication and the CSRF token/cookie from `/auth/session`.

See [Gateway security and Swagger guide](MICROSERVICES-GATEWAY-SECURITY.md) for setup, all service URLs, actual verification results, security boundary and HTTPS limitations. Earlier test counts below are historical milestone results.

## Automatic process recovery

The official launcher now enables a bounded, ownership-checked Windows supervisor after successful startup. Status includes recovery attempts and monitor heartbeat; Stop disables recovery before terminating owned processes. See [recovery architecture, commands and acceptance evidence](MICROSERVICES-RECOVERY.md). Existing runs require an official relaunch to capture exact encrypted launch configuration.

## Quality analysis

[SonarQube and JaCoCo guide](MICROSERVICES-QUALITY.md) documents the dedicated dashboard on port 19000, isolated coverage builds, real before/after findings and remaining limitations. Quality commands do not replace running JARs or restart the application. The root monolith pipeline remains separate.

## Architecture and scope

The primary Angular application in `frontend/` uses same-origin `/api` requests. Its development proxy strips that prefix and sends requests exclusively to API Gateway. Versioned APIs keep their actual `/api/v1/...` paths; Logistics keeps `/logistics`. For example, browser `/api/api/v1/event-stats/summary` becomes Gateway `/api/v1/event-stats/summary`. No monolith process or fallback is used.

```mermaid
flowchart LR
 Browser[Angular frontend] --> Proxy[Same-origin development proxy]
 Proxy --> Gateway[API Gateway]
 Gateway --> Events[Events CQRS and associations]
 Gateway --> Participants[Participants]
 Gateway --> Logistics[Logistics and replica]
 Gateway --> Feedback[Feedback]
 Gateway --> Statistics[Statistics composition]
 Gateway --> Consumer[Logistics consumer]
 Events --> Axon[Axon Server event store]
 Events --> EDB[(events_db)]
 Participants --> PDB[(participants_db)]
 Logistics --> LDB[(logistics_db)]
 Feedback --> FDB[(feedback_db)]
 Statistics --> Events
 Statistics --> Participants
 Statistics --> Logistics
 Statistics --> Feedback
 Config[Config Server] -.-> Events
 Eureka[Eureka] -.-> Gateway
 Apps[Spring applications] --> Zipkin
 Prometheus -->|scrapes| Apps
 Grafana --> Prometheus
```

Java 17, Spring Boot 4.0.9, Spring Cloud 2025.1.4 and Axon 4.13.0 / Server 2025.2.1 remain unchanged. The original monolith/database, existing backend contracts, verification scripts, Axon stack and unrelated infrastructure are preserved. Nothing is pushed.

## Prerequisites and credentials

Use Java 17, Maven wrapper prerequisites, a compatible Node version for Angular 20, MySQL 8 client/server, PowerShell and Docker Desktop's Linux engine for full Axon startup. Existing business accounts must own only their respective schemas. The launcher never starts/stops MySQL80 and never deletes databases or volumes.

Set passwords in the current terminal, without storing them in files:

```powershell
function Read-Secret([string]$label){[System.Net.NetworkCredential]::new('',(Read-Host $label -AsSecureString)).Password}
$env:EVENTS_DB_PASSWORD=Read-Secret 'Events database password'
$env:PARTICIPANTS_DB_PASSWORD=Read-Secret 'Participants database password'
$env:LOGISTICS_DB_PASSWORD=Read-Secret 'Logistics database password'
$env:FEEDBACK_DB_PASSWORD=Read-Secret 'Feedback database password'
$env:GRAFANA_ADMIN_PASSWORD=Read-Secret 'Grafana administrator password'
```

Optional per-service `*_DB_URL` and `*_DB_USERNAME` override defaults. Otherwise Start derives JDBC URLs from DatabaseHost/DatabasePort and uses events, participants, logistics and feedback accounts with events_db, participants_db, logistics_db and feedback_db. These are four independent business databases. Set MYSQL_ADMIN_PASSWORD only when explicitly requesting schema initialization. The existing initializer resets grants/passwords for these dedicated accounts; use `-InitializeDatabases` only for the intended business database server. Passwords must meet that initializer's documented 16?128 character policy. No credentials enter process-state files, committed configuration or demo manifests.

## Persistent storage identity (required before Start)

Existing installations must inspect/adopt their current Axon and observability storage using `Initialize-ApplicationStorage.ps1 -Mode Inspect`, then `-Mode Adopt`. Read-only database inspection requires `MYSQL_ADMIN_PASSWORD`; normal Start validates the original service-account credentials. Do not run schema initialization or select a new event store to bypass a storage mismatch. Preserve `.application/storage.json` outside build output. Fresh empty installations require explicit `-Mode Create -ConfirmNewEnvironment`; this is refused if any business data already exists.

The full procedure, safe credential handoff, external-volume mappings, live restart acceptance and actual current results are in [MICROSERVICES-PERSISTENCE.md](MICROSERVICES-PERSISTENCE.md). Both approved full Stop/Start cycles passed on 9 December 2026 using the existing volumes and schema-specific credentials; the application is operational. If the original terminal is blocked, `Recover-ApplicationCredentials.ps1` can recover and authenticate allowlisted credentials from verified owned processes into an ignored DPAPI bundle. The inspected current Docker stack is healthy; older HTTP 500 notes below are historical evidence.

## Unified launcher

Run commands at repository root:

```powershell
# Inspect available RAM, Docker, MySQL80 and required ports.
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Preflight
# Run all nine Maven verify suites, npm ci, Angular tests and production build.
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Build
# Full Docker Axon + observability + Java + Angular application.
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Start
# Only when dedicated schemas/accounts need provisioning:
# ... -Mode Start -InitializeDatabases -DatabaseHost 127.0.0.1 -DatabasePort 3306
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Status
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode DemoData
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Stop
```

Build before Start; Windows locks running JARs. Each launcher invocation keeps logs in ignored `target/application-TIMESTAMP`. The default ownership manifest is `target/application-state.json`; `-StateFile` supports a separate location, which must also be supplied to Status/Stop/DemoData. Process ownership checks include PID, UTC creation ticks and executable path, preventing a reused PID from causing termination of an unrelated process. Processes stop in reverse order. Each launch reuses the reviewed projects and external volume identities pinned in ignored `.application/storage.json`. Before starting, volume creation timestamps and MySQL server/schema/account identities are validated. Stop validates allowed services and container identities, then stops only those containers, retaining all volumes. See [persistence and lifecycle guide](MICROSERVICES-PERSISTENCE.md). A failed startup triggers owned-process cleanup and records failed status.

Startup uses readiness polling, not fixed startup sleeps: telemetry readiness, Config configuration endpoint, Eureka, each business application's health, Gateway discovery routes, Axon application connection (full mode), Angular page and Angular's proxied Events API. Status reports matching process liveness; it is not a synthetic service-health dashboard. Readiness is established during Start and dependencies can still fail later.

GatewayPort defaults to 18080, FrontendPort 4200, LogisticsPort 18081 and ReplicaPort 18082; all are configurable. DatabaseHost defaults to 127.0.0.1 and DatabasePort 3306. Config/Eureka and remaining Java/telemetry ports follow the established backend conventions. Preflight rejects occupied ports; it never terminates unrelated WSL listeners on 8080/8081. The frontend proxy's GATEWAY_URL is set automatically by the launcher and defaults to http://127.0.0.1:18080 for standalone `npm start`.

## Docker failure and native alternative

The current Docker Desktop Linux daemon returns HTTP 500 for version/inventory and can also leave its CLI waiting. The launcher bounds its version probe to 15 seconds and stops only that owned CLI probe on timeout. No Desktop reset, WSL unregister, prune, volume deletion or unrelated-process termination is attempted. Full Axon command/history/restart execution cannot be claimed under this condition.

For an explicitly partial startup using real native telemetry:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Install-ObservabilityTools.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Start -NativeObservability -WithoutAxon
```

This still starts the CQRS-enabled Events process, but points Axon at an unavailable endpoint. Existing records, participant/logistics/feedback operations and statistics remain usable. Commands fail explicitly; there is no automatic legacy Event creation fallback. The full demo-data initializer refuses to run without a real Axon connection. Native Grafana also uses GRAFANA_ADMIN_PASSWORD; pinned tools/checksums and telemetry limitations are documented in [the observability guide](MICROSERVICES-OBSERVABILITY.md).

To resolve the external blocker, inspect Docker Desktop's Troubleshoot diagnostics and Linux-engine status, and save its diagnostics ID; run `docker version`, `docker info` and `docker ps` until the server responds normally. Check Docker Desktop/WSL updates and available disk space. Use Docker Desktop's supported support/repair process while preserving volumes. Do not run destructive reset/prune/unregister commands. Once the daemon is healthy, stop the partial launcher, then start without WithoutAxon. The launcher will wait for actual Axon connectivity before marking the full application ready.

## URLs

| Surface | Default local URL |
|---|---|
| Application | http://127.0.0.1:4200 |
| Gateway | http://127.0.0.1:18080 |
| Config / Eureka | http://127.0.0.1:8888 / http://127.0.0.1:8761 |
| Logistics / replica / consumer | :18081 / :18082 / :8083 |
| Events / Participants / Feedback / Statistics | :8084 / :8085 / :8086 / :8087 |
| Axon dashboard / gRPC | :8024 / :8124 |
| Prometheus / Grafana / Zipkin | :19090 / :13000 / :19411 |
| Feedback OpenAPI / Swagger | http://127.0.0.1:8086/v3/api-docs /swagger-ui/index.html |

Management and docs URLs are direct technical tools, not business API alternatives. The optional runtime-config.json sets the same-origin API proxy prefix. Production hosting must proxy `/api` with the same stripping behavior to Gateway; serving static files alone does not create a proxy. `npm start` uses proxy.conf.cjs so GATEWAY_URL can be configured. No competing frontend is created.

## Frontend workflows

Dashboard reads Statistics summary and per-event views. It displays actual totals, upcoming count (start date >= today in Africa/Tunis), completed count (end date < today), participants/roles, resource and reservation counts, percentage, reserved cost, Feedback count and count-weighted mean rating. Completed events are computed from successful backend Event views, not total minus upcoming (which would misclassify ongoing events). The weighted rating is derived from successful per-event averages/counts. Dependency errors clear prior dashboard values, show an error and Retry; unavailable metrics do not become healthy zeros.

Events list supports text search and all/upcoming/completed filters. Create routes to `/events/new`. Event create/update posts or puts only CQRS commands. It polls query responses at bounded intervals until all submitted metadata matches, rather than treating HTTP 202 as a projected Event. A pending command retains the numeric ID and offers another projection check without resubmitting the command. Transport failures can leave uncertain outcomes: inspect stored history before retrying writes. No CQRS delete action is provided.

Event details retain actual Feedback and Statistics views, and add a workspace for registered participants, logistics links, reserved cost (from Events' backend calculation), and stored event history. `/events/:id/edit` first loads metadata and queries CQRS ownership. A legacy-owned record is explained and blocked from Axon editing, while its other workflows remain available. An unavailable ownership check also prevents editing. History reads the actual event-store API; legacy/unknown IDs and Axon outages are explicit errors.

Participants management supports list/search/create/edit/roles/archive through Participant Service. Event registration supports adding active participants, listing all registration pages and removing registrations, with backend duplicate/identifier errors surfaced. Archived identities remain visible in existing registrations as supported by the backend.

Logistics management supports create/update/search/reservation/archive. Event links are separate from resource reservations. Association does not reserve or allocate stock; a resource can belong to at most one Event, with backend conflicts surfaced. Removing a link leaves reservation unchanged. Archived links retain identities and contribute no reserved cost. UI cost displays use backend results.

Feedback selects actually registered participants from Events registration APIs and excludes existing reviewers. It allows integer ratings 1?5 and optional comments for events whose end date is before today in Africa/Tunis. The backend remains authoritative for current eligibility, duplicates and concurrent requests. Create/delete refreshes Feedback averages and event statistics. Destructive actions require confirmation. Errors are shown without monolith fallback.

## Demo initialization and repeatability

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-DemoData.ps1 -GatewayUrl http://127.0.0.1:18080
```

The script uses real Gateway APIs and Axon commands. It creates a completed architecture conference, upcoming workshop, four roles, registrations, reserved chairs, an unreserved projector and valid Feedback. Numeric IDs and successful operations are retained in `target/application-demo-records.json`; use `-Manifest` to choose another scenario/server. Repeated runs reuse tracked records and check associations/Feedback before creating duplicates. Event command submission records its intent before sending, so an uncertain transport outcome stops instead of blindly creating another Event. Participant and resource creates are similarly intent-tracked. Never delete a manifest to hide an uncertain create; inspect actual IDs/history and reconcile it. No direct SQL, fake statistics, destructive cleanup or CRUD Event fallback is used. Full demo seeding is unexecuted while Docker/Axon is unavailable.

## Verification results

Verification ran on 2026-12-08 and 2026-12-09 (Africa/Tunis). This milestone changes no backend business code or versions.

| Executed check | Result / evidence |
|---|---|
| Angular tests | 25 passed, zero failures; target/frontend-application-test.log |
| Angular production build | PASS; target/frontend-application-build.log |
| Existing Events/CQRS Maven suite | 31 passed, zero failures/errors/skips; target/events-application-regression.log |
| Launcher start, Angular proxy/Gateway contracts, dependency failure, Stop/Start recovery and persistence | 19 passed; target/application-verification-20261208-235028/results.json |
| Actual headless Edge browser workflow | 8 passed; target/application-browser/results.json |
| Browser resource create/reservation, Event association and backend cost | 3 passed; target/application-browser/logistics-results.json |
| Full preserved business runtime regression | 53 passed; target/business-runtime-20261209-000308/results.json |
| Docker/Axon-backed frontend create/update/history, full Docker launcher and complete CQRS demo seeding | BLOCKED / unexecuted: daemon HTTP 500 |

The launcher integration test used a fresh MySQL server on 13312 and never connected to MySQL80. Its legacy Event fixture was explicitly test-only: it allowed existing workflows to be exercised while Axon was unavailable, and is not a frontend or demo-data fallback. The browser operated against that real distributed stack and created its own additional records through Angular forms. It verified dashboard data, Participant creation/registration, Feedback submission, visible Axon errors, legacy ownership protection, and a responsive dashboard without horizontal overflow at 390 px. It recorded only same-origin `/api/` business traffic. A separate browser workflow created and reserved a resource, linked it to the Event, and observed the backend cost increase from 10.00 to 25.00 DT.

Desktop/mobile dashboard and Event-detail screenshots were captured and inspected under target/application-browser. They use actual backend data. The interactive browser pipe was unavailable; the executed browser checks used the installed Edge in headless mode with an isolated Playwright package under ignored target storage. No frontend dependency was added for that temporary tool.

Reproduce the independent partial-mode launcher checks, retaining logs and isolated databases:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-Application.ps1
# Optional time window for manual/headless browser checks before owned-process cleanup:
# ... -BrowserWindowSeconds 360
```

Read-only quota handling is bounded: GET requests receiving HTTP 429 wait 1100 ms and retry at most twice. Other errors are surfaced, and POST/PUT/DELETE are never automatically retried. The redundant per-Event Feedback average request was removed because the verified Statistics view already supplies average/count values. This keeps the required five-logical-calls-per-second backend policy unchanged.

Corrected development failures:

- First build attempts revealed duplicate dashboard helper insertion and an online Google Fonts inlining dependency. Duplicate helpers were removed and system fonts retain the existing identity without network access.
- Docker stderr initially terminated partial launcher preflight; failure is now captured and reported without defeating the explicit native alternative. A later daemon probe hung; the version probe is now bounded to 15 seconds and its owned process is stopped on timeout. The earlier preflight-only diagnostic was identified by its exact command/parent IDs and cleaned up.
- Windows process executable paths could be empty immediately after Start-Process. Paths are now resolved from the launched executable, and PID/start-time/path ownership checks were verified. A retained Docker exit code was reset after successful Start. Earlier owned processes were identified by recorded start time and cleaned up.
- Browser testing found mutable-field Participant screens were not refreshing after successful writes. Explicit zone change detection restored updates within the existing app.
- Repeated quick reads after Feedback submission triggered the required backend quota. Redundant reads were removed and bounded GET-only 429 retry was added, with tests proving writes are not retried.
- Earlier browser attempts used duplicate display names and exact comment text without accounting for the UI's quotes; locators were corrected to use returned numeric IDs and the rendered text.
- Mobile KPI cards exceeded the available width. Grid minimum widths, card spacing and navigation wrapping were corrected and the 390 px browser check passed.

Earlier failed attempts remain separate from successful evidence. Build/test logs, native binaries, screenshots, temporary browser packages, isolated MySQL data and process state are ignored under target. No secrets are committed. Full command success, updated event-store history and demo-data repeatability still require a healthy Docker/Axon environment and are not claimed as executed here.


Final verification totals for this milestone: **25 Angular tests + 31 Events/CQRS Maven tests**, **19 launcher/API assertions + 11 real-browser assertions + 53 business runtime assertions**. All final runs passed. Launcher partial-mode Preflight and Status were also exercised; script syntax checks passed. Final cleanup found zero listeners on the verification application/telemetry/MySQL ports, and the existing MySQL80 service remained running. The working tree is checkpointed with focused Conventional Commits; no push is performed.


## Interactive Architecture Lab

The opt-in local demonstration workspace is at `/architecture-lab`. See [MICROSERVICES-ARCHITECTURE-LAB.md](MICROSERVICES-ARCHITECTURE-LAB.md) for the allowlisted scenario catalog, actual acceptance evidence, safety boundary and approved activation commands. Normal startup keeps privileged execution disabled. Never run disruptive experiments during unrelated application use.


## University soutenance data

Use `Initialize-DemoData.ps1 -Dataset University` for the tracked realistic portfolio, and `-VerifyOnly -Browser` for actual API/UI reconciliation. See [MICROSERVICES-UNIVERSITY-DEMO.md](MICROSERVICES-UNIVERSITY-DEMO.md) for commands, frozen dates, current IDs/statistics and verified rerun evidence. The original minimal mode remains available.
