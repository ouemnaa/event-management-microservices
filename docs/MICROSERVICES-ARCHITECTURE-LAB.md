# Eventra Architecture Lab

## Purpose and boundary

The existing Eventra frontend has one additional lazy-loaded page, `/architecture-lab`. It uses the existing visual identity, Angular HttpClient authentication/CSRF interceptor and same-origin `/api` proxy. It never sends business requests directly to service ports. There is no new authentication service, competing frontend or cloud infrastructure.

The control plane is deliberately local and opt-in. Gateway `ArchitectureLabController` and `ArchitectureLabService` require both the `architecture-lab` Spring profile and `architecture-lab.enabled=true`. The service refuses a non-loopback server binding. Executions also require the official launcher's `settings.ArchitectureLab=true`; the PowerShell runner requires its inherited `ARCHITECTURE_LAB_ENABLED=true`. Outside this mode, authenticated lab endpoints are absent and the page explains that privileged execution is disabled. Gateway Basic authentication and CSRF remain mandatory.

There is no HTTP shell terminal. The API accepts only a scenario ID from a fixed catalog, a confirmation flag, or an existing UUID execution ID. It accepts no command, SQL, PID, URL, script path, credential or environment override. The fixed PowerShell runner has its own ValidateSet and narrowly allowlisted operations. Operator stdout/stderr stays in ignored local files; the UI exposes sanitized assertions, paths, HTTP codes, timing, trace IDs and owned replacement process IDs only.

## Reused mechanisms

- Existing `demo`-profile provider faults: real six-second latency and invalid typed response.
- Existing OpenFeign consumer, Retry/RateLimiter/CircuitBreaker, explicit fallback and attempt counter. Demo-only bounded attempt timestamps add measured retry spacing without recording payloads or enabling production diagnostics.
- Existing `ApplicationRecovery.ps1` identity checks and `Watch-Application.ps1` restart policy. The lab never manually starts a crashed business JVM or resets restart counters.
- Existing private `probes/database_fault_proxy.py`, now launcher-owned in lab mode, interrupts only Logistics connections to the original MySQL server/schema. MySQL80 and other services' database connections are never stopped. This is an actual datasource/network dependency failure, not a fabricated HTTP 503 or database-daemon crash.
- Existing Axon commands/query/history and bounded projection polling; no CRUD bypass or CQRS deletion is introduced.
- Existing W3C tracing, Zipkin, Micrometer/Prometheus and pinned persistent storage.

The older full verification scripts create isolated services on Config/Eureka ports already used by the application. They are audited as reusable specifications, not blindly launched from HTTP. The lab runner applies their real assertions to the secured current stack.

## Architecture overview

The page shows Angular, Gateway, Config, Eureka, Events, Participants, Logistics client, both Logistics replicas, Feedback, Statistics, four independently owned MySQL databases, Axon and telemetry. Statistics and the facade are stateless and do not receive invented databases. Links open the actual configured local Eureka, Swagger, Axon, Prometheus, Grafana, Zipkin and Sonar dashboards.

JVM health comes from real Actuator responses; registration matches the real Eureka application/port. Database nodes query the actual owner datasource health component. Telemetry nodes use actual infrastructure health and Prometheus scrape target status. Gray UNKNOWN/NOT OBSERVED states are not replaced by green indicators. Each display is timestamped as a snapshot, not a continuously verified guarantee.

## Catalog and evidence

| Scenario | Actual demonstration | Confirmation |
| --- | --- | --- |
| Discovery | Live health and Eureka registration | No |
| Gateway | Missing/invalid authentication 401, authenticated routing 200 | No |
| OpenFeign | Real resource response from facade through discovery | No |
| Load balancing | Sixteen actual `/instance` responses and observed distribution | No |
| Retry/network | Three physical attempts, explicit 503 and measured spacing | Yes |
| Rate limiter | Twelve real concurrent requests with accepted/rejected codes | Yes |
| Circuit breaker | Network failures, OPEN fallback with no attempts, HALF_OPEN/CLOSED recovery | Yes |
| Service unavailability | Kill only owned Logistics JVMs, explicit fallback, supervisor restart | Yes |
| Excessive latency | Existing six-second fault, three five-second read timeouts, HTTP 504 | Yes |
| Incorrect response | Existing invalid typed response, HTTP 502, one physical attempt | Yes |
| Database dependency | Interrupt only owned proxy sockets, real datasource 503, reconnect | Yes |
| Automatic recovery | Owned Events crash, dependent error, replacement/Eureka readiness, retained histories | Yes |
| CQRS | New identifiable Event create/update, projection and actual two-entry history | Yes |
| Tracing | Real W3C trace joins Gateway, facade and Logistics in Zipkin | No |
| Five-failure suite | Incorrect, network, latency, unavailable services, external datasource in sequence | Yes |

Network/circuit/rate/latency experiments affect the shared consumer, so they also require confirmation. A quiet demonstration window is required: unrelated client requests can legitimately change counters, consume permits or modify histories, causing assertions to fail rather than manufacturing a pass.

Every execution has a fresh ID, source `FRESH_LIVE`, request ledger, explicit assertions, measured duration, cleanup checks and a terminal verdict. While restoring, status remains RUNNING. A queued run is not success. Recovery timing records detection/spawn/readiness from actual supervisor state. Batch rate-limiter timing is explicitly measured until response collection, not falsely presented as independent server latency.

Execution history is persisted under ignored `.application/lab/runs` and ordered by timestamps. JSON export contains the selected sanitized report. Previously recorded milestone evidence appears separately with its original date and `PREVIOUSLY_RECORDED` label; it is never a fresh test or a live health indicator.

## Cancellation and intentional Stop

One Gateway execution is allowed at a time; a shared named mutex also serializes runner processes across Gateway restarts and CLI invocation. Cancel writes a signal, not a forced process kill. In-flight bounded HTTP calls can finish before cancellation is observed. The `finally` path removes the database fault marker, waits for any supervisor-owned replacements, closes/recoveries the real consumer circuit as needed, verifies business health and waits for all ten Prometheus targets to recover.

The official Stop first closes admission, signals active runs and waits for their cleanup mutex **while recovery is still enabled**. If cleanup does not finish, Stop refuses to proceed. Only then does normal Stop disable the supervisor and terminate identity-matched owned processes/containers. It never stops MySQL80 or deletes data/volumes.

The Java per-run restart budget remains three attempts. A destructive lab scenario refuses to consume the final reserved attempt when a target already has two restarts. Repeated demonstrations can therefore require an approved official relaunch. There is no silent budget reset.

CQRS demonstrations retain one new `ARCH-LAB-<run>` Event because deletion is unsupported. They update only that new Event. Existing history hashes are checked before/after scenarios. An uncertain command is never blindly retried.

## Startup and verification commands

After approval, one complete official Stop/build/Start cycle deploys the pending Sonar fixes and enables lab mode. The activation helper verifies existing database/Gateway/Grafana credentials, records all history hashes and validates pinned storage before Stop. It refuses to overwrite an earlier activation baseline or automatically repeat an uncertain lifecycle step.

```powershell
# Isolated checks; these do not disrupt the application.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ArchitectureLab.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ApplicationStorage.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ApplicationRecovery.ps1
npm.cmd --prefix frontend test
npm.cmd --prefix frontend run build

# Read-only real browser proof that the lab is disabled before opt-in.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ArchitectureLab.ps1 -DisabledBaseline

# Only after explicit approval of Stop/build/Start and actual controlled faults:
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Enable-ArchitectureLab.ps1 -ApproveRestart
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ArchitectureLab.ps1 -ApproveDisruption
```

Normal opt-in startup is `Start-Application.ps1 -Mode Start -ArchitectureLab`; the local database proxy port defaults to 18771 and is configurable with `-LabDatabaseProxyPort`. Runtime JAR builds are refused unless official Stop has completed. Normal startup without this flag keeps fault endpoints and privileged controls disabled. Returning to normal mode requires an approved official Stop/Start; the runner does not silently restart the whole application.

## Verification status

The user approved initial activation and a second stability deployment. Both used official Stop/Start, verified all database/Gateway credentials before Stop and retained pinned storage plus all seven original Event histories. Fresh backend artifacts include the prior Sonar fixes.

The initial full reactor run exposed a flaky 50 ms Feign fixture timeout: invalid-response handling correctly returned 502 but occasionally timed out once under build load. The fixture now uses a 1000 ms timeout and a deliberately longer 1500 ms timeout response; assertions and production 5000 ms timeout remain unchanged. The repeated full reactor passed 133 tests. Subsequent fresh Gateway runs added Windows UTF-8 BOM and HTTP/1.1 compatibility coverage, bringing the combined current module reports to **135 tests, zero failures** (Gateway 31, Events 52, Logistics client 22, Logistics 14, Feedback 7, Statistics 4, Participants 3, Config 1, Eureka 1).

Angular: **59 tests passed**, production build passed. Isolated safety checks: **8 Lab + 24 storage + 19 supervisor**. Ten PowerShell scripts parse and the browser runner passes `node --check`.

Early live attempts remain recorded as failures: the Logistics catalogue had no active resources, and Angular's Vite/Node development server exited with `ECONNRESET` during probing. One user-approved resource (#11) was created through the Gateway. Gateway probes now use HTTP/1.1 without h2c upgrades; Windows atomic report replacements and transient frontend reads receive bounded read-only retries. A later real snapshot showed **20/20 UP**, rather than masking the original UNKNOWN status.

Final live acceptance: **10 PASSED runs + one expected CANCELLED run**, **183 actual scenario assertions**, **24 resumed browser checks**, and **14 read-only browser checks**. The resume re-read every earlier successful UUID from the real server; it did not recreate Events or repeat completed crashes. The five-failure suite covers incorrect response, network, >5-second latency, unavailable services and external database failure as real sub-scenarios.

| Scenario | Actual verdict | Duration including restoration | Assertions |
|---|---|---:|---:|
| discovery | PASSED | 4.974 s | 18 |
| gateway | PASSED | 3.855 s | 11 |
| feign | PASSED | 3.886 s | 9 |
| balance | PASSED | 11.102 s | 25 |
| rate-limit | PASSED | 6.952 s | 11 |
| circuit | PASSED | 44.618 s | 13 |
| five-failures | PASSED | 159.151 s | 45 |
| recovery | PASSED | 51.746 s | 18 |
| cqrs | PASSED | 11.502 s | 19 |
| tracing | PASSED | 5.466 s | 11 |
| database | CANCELLED | 20.315 s | 3 |

Final state: **20/20 observed nodes UP**, **10/10 Prometheus targets UP**, recovery enabled, original activation history hashes unchanged, pinned storage/owned container identities valid, no outage marker. CQRS Event **#9** has actual `EventCreatedEvent`/`EventUpdatedEvent` entries, sequences 0/1 and a matching projection (25.50 budget; 2020-01-01 to 2020-01-02). It remains available at `/events/9`. Resource #11 was verified unchanged/unassigned and archived using its supported API after testing. To run resource scenarios again, create/select a real active resource through Logistics; the Lab never silently seeds one. A fresh request and browser review verified the resulting **BLOCKED** prerequisite state.

Measured recovery: Logistics A detection **0.750 s**, spawn **3.698 s**, observed readiness **22.067 s**; Logistics B **0.786 s / 4.054 s / 22.068 s**. Events **2.147 s / 5.513 s / 40.385 s**. Readiness includes process ownership and Eureka checks. The final Zipkin trace `0ae40d0ad6354a9cbbad3295092b500a` has **10 actual spans** spanning Gateway, Logistics client and Logistics service.

See [sanitized machine-readable evidence](evidence/architecture-lab-20261210.json), [desktop](evidence/architecture-lab-20261210/overview.png), [mobile](evidence/architecture-lab-20261210/mobile.png), [distribution](evidence/architecture-lab-20261210/load-balancing.png), [five failures](evidence/architecture-lab-20261210/five-failures.png), [CQRS history](evidence/architecture-lab-20261210/cqrs-history.png), [cancellation](evidence/architecture-lab-20261210/cancellation.png) and [BLOCKED state](evidence/architecture-lab-20261210/blocked-prerequisite.png). Screenshots retain their actual observation times; the earlier resilience captures precede the separate Zipkin restoration.

Fresh unit/build logs are ignored under `target/lab-*`; full raw local runs remain under `.application/lab/runs`. Failed attempts are retained and summarized in the evidence. Commands were not blindly retried, no prior business Event was overwritten and no database/volume was reset.


## Files belonging to this milestone

- `frontend/src/app/features/architecture-lab.service.ts`: typed, same-origin authenticated Lab API.
- `frontend/src/app/features/architecture-lab.component.{ts,html,scss,spec.ts}`: architecture, scenarios, evidence, confirmation, polling, export, responsive UI and seven tests.
- `frontend/src/app/app.routes.ts`, `frontend/src/app/app.html`: lazy route and one navigation entry. The pre-existing frontend redesign remains outside this milestone commit.
- `frontend/e2e/verify-architecture-lab.cjs`: real Edge/Playwright acceptance with actual Gateway requests, fault confirmation, cancellation and screenshots.
- `microservices/api-gateway/src/main/java/tn/fst/gateway/lab/{ArchitectureLabController,ArchitectureLabService}.java`: opt-in authenticated allowlisted local control plane and measured health.
- `microservices/api-gateway/src/test/java/tn/fst/gateway/{GatewaySecurityTest,ArchitectureLabHttpTest}.java`, `lab/ArchitectureLabSafetyTest.java`: disabled-by-default, security, CSRF, path/operation guards, BOM, history and HTTP compatibility tests.
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/{controllers/DemoController,services/ResilientCalls}.java`: bounded demo-profile attempt timestamps.
- `microservices/logistics-client/src/test/java/tn/fst/logisticsclient/services/DemoAttemptTelemetryTest.java`, `FeignHttpTest.java`: real delay/production-off tests and reliable timeout fixture.
- `microservices/scripts/{ArchitectureLab,Build-ArchitectureLab,Enable-ArchitectureLab,Invoke-ArchitectureScenario,Test-ArchitectureLab,Verify-ArchitectureLab}.ps1`: guarded activation, execution, cancellation, build and reproducible verification.
- `microservices/scripts/Start-Application.ps1`: explicit lab mode, owned database proxy, demo profiles and Stop coordination.
- `microservices/scripts/{Verify-ApplicationPersistence,Verify-ApplicationRecovery}.ps1`: preserve new mode flags during existing lifecycle verifications.
- This guide, the application-guide cross-link and sanitized `docs/evidence/architecture-lab-*` artifacts.

## Demonstration sequence

1. Sign in and open Architecture Lab. Refresh the timestamped topology and explain four data owners, two Logistics instances and the stateless facade/Statistics service.
2. Run discovery and Gateway authentication. Show actual assertions and 401/200 request codes.
3. Run load balancing and show the observed per-port distribution; it is not an assumed split.
4. In a quiet window, explicitly confirm retry, circuit or the five-failure suite. Expand actual attempt timings, fallback responses and restoration checks.
5. Confirm CQRS once. Open the retained numeric Event ID in Eventra and show its projected state and two Axon history entries.
6. Run tracing and open the actual linked Zipkin trace. Export the sanitized execution JSON and distinguish these fresh runs from recorded milestone evidence.

## Operational limitations

This is a shared local operator interface over HTTP, not production administration. Basic authentication requires HTTPS outside a trusted local machine. The browser session and the operator's Windows DPAPI credentials are reused; no new multi-user authorization model is introduced. Direct loopback service endpoints retain the existing local security boundary.

Use a quiet window: concurrent business traffic can change limiter permits, retry counters or histories and legitimately fail assertions. Resource scenarios require an active real Logistics resource; missing fixtures report BLOCKED and are never auto-created. CQRS creates one retained record because deletion is unsupported. Histories show at most 50 local reports; complete ignored files remain on disk. Recovery remains bounded at three restarts per process/run, with the last attempt reserved by disruptive scenarios. The proxy and Angular development server are launcher-owned but not newly added to the Java supervisor's restart allowlist.

The database scenario interrupts real connections through a private owned proxy; it does not stop MySQL80 or prove recovery from a database-daemon crash. Cancellation is cooperative and waits for bounded requests/cleanup. A terminal cleanup failure requires operator review. The new Lab changes have regression tests; the prior passing SonarQube gate is historical and is not claimed as a fresh analysis of this milestone.

For an explicitly approved subsequent deployment, use a new evidence folder rather than overwriting the baseline:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Enable-ArchitectureLab.ps1 -ApproveRestart -GatewayOnly -ActivationName lab-approved-update-001
```

`-GatewayOnly` is appropriate only when Gateway is the sole changed runtime JAR. Never replace a running recovery-tracked JAR; the helper requires official Stop first. Interrupted activation must be inspected before using `-ResumeStopped` or read-only `-ConfirmRunning`; neither is an implicit second Stop.


## Zipkin failure discovered during acceptance

The owned Zipkin container was found exited: JVM `OutOfMemoryError` appeared in Armeria-thread logs, Docker reported exit code 0, `OOMKilled=false`, and the bounded `on-failure:3` policy had not restarted it. The logs establish a JVM memory failure; they do not establish its precise allocation cause. The Lab correctly refused to claim successful tracing.

After separate approval, `Restore-ArchitectureLabZipkin.ps1` recreated only that already-exited owned container using the same pinned image and port. It validated original IDs/image/storage, checked Prometheus/Grafana IDs remained unchanged and atomically published the replacement Zipkin ID into launcher ownership. A subsequent live check proved that it refuses to replace a running container.

Zipkin now has `MEM_MAX_SPANS=10000`, `-XX:ActiveProcessorCount=2` and `-XX:+ExitOnOutOfMemoryError`, retaining its 256 MB heap and existing bounded restart policy. The native option uses the same bounds on the next approved launch; native execution was not tested here. No Axon, MySQL, Prometheus or Grafana data was changed. Zipkin remains an in-memory trace store: the earlier stopped JVM's volatile traces were already lost, and older traces can be evicted at the cap. There is no claim of durable Zipkin storage or a long-duration soak after this fix. The memory-cap and JVM flag follow [Zipkin's documented configuration](https://github.com/openzipkin/zipkin/blob/master/zipkin-server/README.md) and [Docker example](https://github.com/openzipkin/zipkin/blob/master/docker/examples/docker-compose.yml).

Added files for this discovered blocker: `microservices/scripts/Restore-ArchitectureLabZipkin.ps1` and the bounded Zipkin settings in `microservices/infrastructure/observability/compose.yml`. No general Docker administration endpoint was exposed.

```powershell
# Inspection only; refuses running/unowned/unexpected containers.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Restore-ArchitectureLabZipkin.ps1
# Run -ApproveRestore only after explicit approval of the concrete stopped-container plan.

# Read-only review of actual persisted CQRS history and existing views.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ArchitectureLab.ps1 -ReviewOnly -OutputDirectory .application/lab-review
# After inspecting a partial execution and approving remaining disruptive work, resume
# only missing scenarios. Actual successful UUIDs and revisions are revalidated first.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ArchitectureLab.ps1 -ApproveDisruption -ResumeFrom .application/lab-browser-complete/results.json -OutputDirectory .application/lab-resumed
```

KAN-27 is the Architecture Lab/visual evidence acceptance ticket. KAN-33 describes a wider business-page visual-state catalogue; this milestone does not claim to have completed that separate scope or a new full business CRUD acceptance suite. Existing pages were reviewed read-only here.
