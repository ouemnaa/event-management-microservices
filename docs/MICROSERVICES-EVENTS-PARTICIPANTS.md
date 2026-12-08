# Events and Participants microservices

This milestone builds an independent academic architecture with fresh data. The monolith, its database, frontend, Jenkins and deployment tooling are unchanged. There is no historical migration, shadow replica, dual write, outbox or compatibility projection.

The completed Logistics milestone was checkpointed locally as `8971170` before implementation. Nothing was pushed. Java 17, Spring Boot 4.0.9 and Spring Cloud 2025.1.4 match the existing microservices.

## Architecture

```mermaid
flowchart LR
    User --> Gateway[Gateway :8080]
    Gateway -->|/api/v1/events| Events[events-service :8084]
    Gateway -->|/api/v1/participants| Participants[participant-service :8085]
    Events -->|GET via OpenFeign, Eureka and LoadBalancer| Participants
    Events --> EventDB[(events_db)]
    Participants --> ParticipantDB[(participants_db)]
    Gateway -->|existing routes| Logistics[Logistics :8081 and consumer :8083]
    Logistics --> LogisticsDB[(logistics_db)]
    Config[Config Server :8888] -. required configuration .-> Events
    Config -.-> Participants
    Eureka[Eureka :8761] -. registration and discovery .-> Events
    Eureka -.-> Participants
    Monolith[Unchanged monolith :8089/events] --> LegacyDB[(Unchanged legacy database)]
```

| Application | Responsibility | Database |
|---|---|---|
| participant-service | Participant identity, global task, CRUD and archival | participants_db |
| events-service | Event metadata, cost field, date queries and registration associations | events_db |
| Logistics services | Previously verified business service and consumer | logistics_db (provider only) |
| Gateway | Explicit discovery-based routes, preserving paths | None |
| Config Server | Native `microservices/config-repo`, optional CONFIG_REPO_LOCATION | None |
| Eureka | Discovery server, no self-registration | None |

Each service has its own restricted MySQL account. Sharing a MySQL server is supported. Neither new service accesses the monolith schema or another service's schema. There is no shared Java entity dependency.

## Domain and consistency decisions

Participants preserve `idPart`, `nom`, `prenom`, and `tache` (INVITE, ORGANISATEUR, SERVEUR, ANIMATEUR). Names are trimmed, required and limited to 255 characters. Task is required. `active` is an explicit additional field.

Events preserve `idEvent`, `description`, `dateDebut`, `dateFin`, and `cout`. Description is required, trimmed and limited to 255 characters. Dates are required, inclusive, and the end cannot precede the start. Upcoming uses `dateDebut >= today` in Africa/Tunis. Range queries filter start dates inclusively; they are not overlap queries. Lists are ordered by start date, then ID.

`cout` is an explicitly supplied non-negative amount with up to two decimal places, stored as BigDecimal/DECIMAL(14,2). It is not recalculated from Logistics in this milestone. The monolith's scheduler targeting one named organizer is not copied: the new Event owns no Logistics or Participant JPA relationship. The float-to-decimal representation is a deliberate new-API decision, not a historical-data migration.

`event_registration` stores event_id and participant_id scalar identifiers, with a database unique constraint named `uk_registration_event_participant`. It has no cross-service foreign key or JPA relationship. Only local Event operations manipulate these associations.

Registration first verifies the Event locally, then calls Participant Service's GET. A nonexistent participant yields 404; an archived participant yields 409. Dependency failure yields an explicit error and **does not create a registration**. The successful remote validation is followed by a short local transaction which locks the Event row, checks duplicates and inserts/flushed the registration. Event deletion and registration removal use that same Event-row lock. No remote call occurs while holding a local database transaction.

### Deletion policy

- Event DELETE returns 409 while registrations exist. Remove registrations first, then delete. A missing Event is 404.
- Participant DELETE archives it (`active=false`), returns 204 and retains its identity permanently. Repeated archival is 204; nonexistent ID is 404. GET by ID still returns the archived record, while the default list excludes it. `includeArchived=true` includes it.
- Archived participants cannot be updated or newly registered. Existing registrations remain readable with active=false. Removing a registration needs no Participant call, so cleanup works during a Participant outage.
- A participant can be archived between the remote validation and local registration commit. The check is validation-at-read-time; archival never physically removes the identity, so this race cannot create an orphan. Strict globally atomic eligibility would need a different protocol and is outside this academic milestone.

## API contracts

All paths work directly at the owning port and through Gateway :8080. The Gateway does not rewrite paths. Legacy `/events/**` is not redirected.

### Participants

| Method | Path | Success |
|---|---|---|
| POST | /api/v1/participants | 201 + Location + Participant response |
| GET | /api/v1/participants | 200, active participants |
| GET | /api/v1/participants?includeArchived=true | 200, all participants |
| GET | /api/v1/participants/{id} | 200, including archived identities |
| PUT | /api/v1/participants/{id} | 200, replace editable attributes |
| DELETE | /api/v1/participants/{id} | 204, archive |
| GET | /api/v1/participants/batch?ids=1,2 | 200, matching records including archived; 1-100 IDs |

Write request:

```json
{"nom":"Ouertani","prenom":"Emna","tache":"ORGANISATEUR"}
```

Response adds `idPart` and `active`. Participant owns no event memberships. The task remains global per participant, matching the monolith's original semantics.

### Events

| Method | Path | Success |
|---|---|---|
| POST | /api/v1/events | 201 + Location + Event response |
| GET | /api/v1/events | 200, ordered Event list |
| GET | /api/v1/events?startFrom=2027-01-01&startTo=2027-01-31 | 200, inclusive start-date filter |
| GET | /api/v1/events/upcoming | 200, starts today or later |
| GET | /api/v1/events/{id} | 200, Event response |
| PUT | /api/v1/events/{id} | 200, replace metadata |
| DELETE | /api/v1/events/{id} | 204, only with no registrations |
| POST | /api/v1/events/{id}/participants/{participantId} | 201, new registration |
| GET | /api/v1/events/{id}/participants?page=0&size=100 | 200, participant-detail list for this registration page |
| GET | /api/v1/events/{id}/participants/count | 200, `{"count":1}` |
| DELETE | /api/v1/events/{id}/participants/{participantId} | 204; missing registration is 404 |

Event write request:

```json
{"description":"Microservices conference","dateDebut":"2027-01-10","dateFin":"2027-01-11","cout":125.50}
```

Response adds `idEvent`. No nested entity graphs are accepted. Both date-range parameters must be supplied together. Participant-detail pagination defaults to page=0/size=100, with size 1-100. Count is local and remains available when Participant Service is down.

The details page is fetched with one batched Participant GET, then restored to registration order. This avoids exhausting five permits for a single page of more than five participants. Missing, duplicate, malformed or incomplete dependency responses fail explicitly rather than silently omitting identities. A legitimately empty registration page makes no remote call.

### Errors

DTO validation, malformed JSON/enum/date and invalid ranges return 400; missing local records or participants return 404; duplicates, archived writes and registered-Event deletion return 409. Database/transaction-start connection failures return sanitized 503. Dependency errors use codes such as PARTICIPANT_UNAVAILABLE (503), PARTICIPANT_CIRCUIT_OPEN (503), PARTICIPANT_TIMEOUT (504), INVALID_PARTICIPANT_RESPONSE (502) and RATE_LIMITED (429, Retry-After: 1). These responses never fabricate a successful registration or participant.

## Configuration, discovery and resilience

Config Server reads the new `events-service.yml` and `participant-service.yml` along with shared `application.yml`. Both services require Config Server during startup and register under stable service names. `SERVER_PORT`, `CONFIG_SERVER_URL`, `EUREKA_URL` and `SERVICE_IP` follow Logistics conventions.

`ParticipantFeignClient` uses `name="participant-service"` without a normal hardcoded URL. Spring Cloud LoadBalancer resolves Eureka instances. The new service does not require an `events-client` application. Only idempotent Participant **GETs** are retried; registration POSTs themselves are not automatically retried by Gateway or Feign.

Resilience4j core decorators preserve the working Logistics policy:

```text
Participant lookup -> RateLimiter -> CircuitBreaker -> Retry -> Feign + response validation
```

- Three total attempts, 500 ms between attempts.
- Five logical remote calls per one-second refresh period, zero wait for permits.
- Breaker window 10 logical calls, minimum 5, 50% failure threshold, 10-second OPEN duration, three HALF_OPEN trials.
- Feign connect timeout 1 second; read timeout 5 seconds per attempt.
- Retry transient network failures and HTTP 500/502/503/504; no retries for business 4xx, rate limiting, open breaker or invalid response.
- Feign/LoadBalancer automatic retries and nested Feign circuit-breaker wrapping are disabled.
- Fallback is an explicit non-success HTTP response after policy execution.
- Per-attempt read timeout means three slow attempts can take roughly 16 seconds. Gateway retains its 20-second timeout.

The policy applies to normal participant existence checks and batched participant-detail retrieval. Metadata and local counts do not depend on Participant availability. The quota is per Event instance and fixed-period, not a global rolling-second limiter. Resilience instances are named participantService, separate from Logistics' logisticsService.

With the Event `demo` profile only, `GET :8084/demo/participants/state` exposes breaker state, Feign invocation count and transition history. It does not inject failures, force state changes or bypass normal validation. This diagnostic path is not a Gateway route. Actuator health and Prometheus are exposed directly at both services; database errors are not exposed in health details.

## Database initialization and credentials

Run from repository root. Use a new academic MySQL instance or schema accounts, not the monolith datasource. `Initialize-BusinessDatabases.ps1` creates three schemas and `%`-host accounts named events, participants and logistics, removes prior direct grants from these named accounts and grants privileges only within the matching schema. Re-running it is idempotent for these dedicated accounts and updates their passwords to the supplied values. Do not use this script against an installation where those usernames serve other purposes.

Passwords must be 16-128 characters from the documented safe alphabet in the script; random hex is suitable. No real passwords are committed or written to stdout. The initializer invokes mysql with credentials temporarily in process environment and SQL through stdin, never command-line password arguments, then restores MYSQL_PWD. Use the same passwords when restarting services.

```powershell
# Repository root, Java 17 and MySQL 8 client/server installed.
function Read-Secret([string]$label) {
    $value = Read-Host $label -AsSecureString
    return [System.Net.NetworkCredential]::new('', $value).Password
}
$env:MYSQL_ADMIN_PASSWORD = Read-Secret 'MySQL administrator password'
$env:EVENTS_DB_PASSWORD = Read-Secret 'New Events password (16+ safe characters)'
$env:PARTICIPANTS_DB_PASSWORD = Read-Secret 'New Participants password (16+ safe characters)'
$env:LOGISTICS_DB_PASSWORD = Read-Secret 'New Logistics password (16+ safe characters)'
.\microservices\scripts\Initialize-BusinessDatabases.ps1 -DatabaseHost 127.0.0.1 -DatabasePort 3306
Remove-Item Env:MYSQL_ADMIN_PASSWORD

$env:EVENTS_DB_URL = 'jdbc:mysql://localhost:3306/events_db?connectTimeout=1000&socketTimeout=3000'
$env:EVENTS_DB_USERNAME = 'events'
$env:PARTICIPANTS_DB_URL = 'jdbc:mysql://localhost:3306/participants_db?connectTimeout=1000&socketTimeout=3000'
$env:PARTICIPANTS_DB_USERNAME = 'participants'
$env:LOGISTICS_DB_URL = 'jdbc:mysql://localhost:3306/logistics_db?connectTimeout=1000&socketTimeout=3000'
$env:LOGISTICS_DB_USERNAME = 'logistics'
```

Variables must be set in the respective service process/terminal. Default usernames and new-service URLs match the initializer; passwords have no committed default. The shared host/port is acceptable; grants enforce ownership. Hibernate ddl-auto=update creates/updates service tables for this development setup, using schema-local DDL privileges. No migration of legacy data is performed.

## Build and startup: PowerShell

From repository root:

```powershell
$modules = 'config-server','eureka-server','api-gateway','logistics-service','logistics-client','participant-service','events-service'
foreach ($module in $modules) {
    .\mvnw.cmd -B -f "microservices/$module/pom.xml" verify
    if ($LASTEXITCODE -ne 0) { throw "Verification failed: $module" }
}
```

Stop a service before rebuilding its executable JAR on Windows. Each following command runs in a **separate terminal at the repository root**. Set the owning database variables/password in each business-service terminal first; do not accidentally carry SERVER_PORT from another service.

```powershell
# Terminal 1
java -jar microservices/config-server/target/config-server-0.0.1-SNAPSHOT.jar
# Terminal 2
java -jar microservices/eureka-server/target/eureka-server-0.0.1-SNAPSHOT.jar
# Terminal 3, EVENTS_DB_* configured
java -jar microservices/events-service/target/events-service-0.0.1-SNAPSHOT.jar
# Terminal 4, PARTICIPANTS_DB_* configured
java -jar microservices/participant-service/target/participant-service-0.0.1-SNAPSHOT.jar
# Terminal 5, LOGISTICS_DB_* configured
java -jar microservices/logistics-service/target/logistics-service-0.0.1-SNAPSHOT.jar
# Terminal 6
java -jar microservices/logistics-client/target/logistics-client-0.0.1-SNAPSHOT.jar
# Terminal 7
java -jar microservices/api-gateway/target/api-gateway-0.0.1-SNAPSHOT.jar
```

Wait for Eureka registration and cached discovery propagation before Gateway calls. Config Server endpoints `/events-service/default` and `/participant-service/default` show the served configuration. Do not expose Config Server publicly; configuration contains references to secrets, not passwords.

Example fresh demonstration data:

```powershell
$p = Invoke-RestMethod http://localhost:8080/api/v1/participants -Method Post -ContentType application/json -Body '{"nom":"Demo","prenom":"Emna","tache":"ORGANISATEUR"}'
$e = Invoke-RestMethod http://localhost:8080/api/v1/events -Method Post -ContentType application/json -Body '{"description":"Microservices conference","dateDebut":"2027-01-10","dateFin":"2027-01-11","cout":125.50}'
$registration = "http://localhost:8080/api/v1/events/$($e.idEvent)/participants/$($p.idPart)"
Invoke-WebRequest $registration -Method Post -UseBasicParsing   # 201
Invoke-RestMethod "http://localhost:8080/api/v1/events/$($e.idEvent)/participants"
Invoke-RestMethod "http://localhost:8080/api/v1/events/$($e.idEvent)/participants/count"
# Repeating the registration gives 409, not a second row.
# Windows PowerShell throws for non-success; curl.exe -i also shows status and body.
```

## Executable runtime verification

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-EventsParticipants.ps1
# Optional binary/port overrides:
# ... -MySqlServer 'D:\MySQL\bin\mysqld.exe' -DatabasePort 13308
```

The verifier creates an isolated MySQL 8 data directory under ignored `target/events-participants-runtime-<timestamp>`, binds it to loopback on 13308, and generates random passwords in memory for the three restricted service accounts. It provisions twice to prove idempotency, verifies cross-schema access denial, and runs all seven applications. It does not use the installed MySQL80 service or any monolith schema. The disposable administrator has an empty password bound to loopback; business services use the generated restricted credentials.

The script performs the required create/register/list/duplicate/missing/outage/restart/recovery sequence through Gateway, tests deletion behavior and date filters, checks existing Logistics provider and consumer routes, restarts the isolated database and business services to check persistence, and checks metrics. Only verification-owned processes are stopped in finally. Process environment is restored and no password is retained in logs or generated config. Logs, database files, and results.json are retained locally for inspection.

The original `Verify-Logistics.ps1` is unchanged and remains a separate regression command.

## Verification results

Maven verification executed on 2026-12-08 with Java 17, without skipping tests:

| Module | Tests | Failures/errors/skips | Build |
|---|---:|---|---|
| participant-service | 2 | 0 / 0 / 0 | SUCCESS |
| events-service | 14 | 0 / 0 / 0 | SUCCESS |
| config-server | 1 | 0 / 0 / 0 | SUCCESS |
| api-gateway | 3 | 0 / 0 / 0 | SUCCESS |
| logistics-service | 4 | 0 / 0 / 0 | SUCCESS |
| logistics-client | 16 | 0 / 0 / 0 | SUCCESS |
| Total | 40 | 0 / 0 / 0 | All passed |

Exact command for each row: `.\mvnw.cmd -B -f microservices/<module>/pom.xml verify`. Logs are `target/<module>-verify.log`; individual reports are `microservices/<module>/target/surefire-reports/`.

New tests include real local HTTP, JPA/H2 persistence, DTO validation, CRUD/archive behavior, date filtering, paginated batch lookup, missing records, database uniqueness bypassing the service check, concurrent duplicate requests, Feign errors/timeouts, no registration on failed validation, three total retries with 500 ms spacing, HTTP 429 Retry-After exclusion, rate limiting and breaker recovery. HTTP dependency fixtures verify protocols and do not substitute for real Eureka/MySQL runtime evidence.

Final real-stack verification completed on 2026-12-08 with exit code 0: **42 runtime assertions passed**. It used native MySQL 8.0.40, all seven running applications, random restricted database credentials, Eureka discovery and actual Gateway/Feign calls. No mocks or alternated responses were used in this runtime run. After cleanup, no verification listeners remained on ports 8888, 8761, 8080, 8081, 8083, 8084, 8085 or 13308; the installed MySQL80 service remained Running. The monolith database and original frontend were not used or changed.

Exact command: `powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-EventsParticipants.ps1`.

Raw local evidence: [results.json](../target/events-participants-runtime-20261208-212125/results.json), with per-process logs in the same ignored directory. Re-running the script produces a new timestamped directory; generated databases and logs are not committed.

| Runtime assertion | Result |
|---|---|
| Database initialization is idempotent | PASS |
| Account events cannot access another service schema | PASS |
| Account participants cannot access another service schema | PASS |
| Account logistics cannot access another service schema | PASS |
| Create participant through Gateway | PASS |
| Create event through Gateway | PASS |
| Register participant via discovered Feign call | PASS |
| Retrieve registered participant details | PASS |
| Duplicate registration returns 409 | PASS |
| Nonexistent participant returns 404 | PASS |
| Event deletion blocked while registrations exist | PASS |
| Event date filter preserves start-date semantics | PASS |
| Participant outage rejected without false registration success | PASS |
| Participant outage leaves no registration | PASS |
| Participant outage opens circuit | PASS |
| Participant recovery permits registration | PASS |
| Circuit recovers through HALF_OPEN to CLOSED | PASS |
| Participant deletion archives identity | PASS |
| Archived participant remains identifiable in existing registration | PASS |
| Archived participant cannot create new registrations | PASS |
| Create batch participant 1 | PASS |
| Register batch participant 1 | PASS |
| Create batch participant 2 | PASS |
| Register batch participant 2 | PASS |
| Create batch participant 3 | PASS |
| Register batch participant 3 | PASS |
| Create batch participant 4 | PASS |
| Register batch participant 4 | PASS |
| Create batch participant 5 | PASS |
| Register batch participant 5 | PASS |
| Create batch participant 6 | PASS |
| Register batch participant 6 | PASS |
| Six participants resolve through one real Feign batch call | PASS |
| Registration details pagination works through Gateway | PASS |
| Existing Logistics creation through Gateway still works | PASS |
| Existing Logistics Feign consumer still works | PASS |
| Registration removal works without remote write | PASS |
| Event and registration persist after services and MySQL restart | PASS |
| Participant archival persists independently | PASS |
| Logistics data persists in its own schema | PASS |
| Events exposes resilience metrics | PASS |
| Participants exposes Prometheus metrics | PASS |


## Remaining limitations

- No authentication or authorization; participant IDs are supplied by callers in this academic setup.
- Participant deletion is archival, not privacy erasure. Archived names remain readable for registrations.
- Eligibility is checked at remote-read time; no distributed transaction or globally atomic archive/register operation.
- Metadata and participant listing are simple lists; registration details are paged in batches of at most 100.
- Existing routes/frontends keep using the monolith. New services have fresh IDs and data, independent of legacy identities.
- No Feedback, CQRS/Axon, cross-service cost calculation or distributed Statistics.
- Development schema updates, single Config/Eureka, local default addresses, per-instance quotas and synchronous timeouts remain inherited academic limitations.
- Future write retries require idempotency design. This milestone retries only downstream GETs.

## Implementation file inventory

The Logistics checkpoint contains the earlier milestone. Changes after that checkpoint are confined to:

- `docs/MICROSERVICES-EVENTS-PARTICIPANTS.md`
- `microservices/config-repo/api-gateway.yml`
- `microservices/config-repo/events-service.yml`
- `microservices/config-repo/participant-service.yml`
- `microservices/config-server/src/test/java/tn/fst/config_server/ConfigServerApplicationTests.java`
- `microservices/events-service/pom.xml`
- `microservices/events-service/src/main/java/tn/fst/events/EventsServiceApplication.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/ApiErrors.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/DemoStateController.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/EventController.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/EventResponse.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/EventWriteRequest.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/ParticipantErrors.java`
- `microservices/events-service/src/main/java/tn/fst/events/clients/ParticipantDirectory.java`
- `microservices/events-service/src/main/java/tn/fst/events/clients/ParticipantFeignClient.java`
- `microservices/events-service/src/main/java/tn/fst/events/clients/ParticipantResponse.java`
- `microservices/events-service/src/main/java/tn/fst/events/config/ResilienceConfiguration.java`
- `microservices/events-service/src/main/java/tn/fst/events/config/ResilienceProperties.java`
- `microservices/events-service/src/main/java/tn/fst/events/domain/Event.java`
- `microservices/events-service/src/main/java/tn/fst/events/domain/Registration.java`
- `microservices/events-service/src/main/java/tn/fst/events/persistence/EventRepository.java`
- `microservices/events-service/src/main/java/tn/fst/events/persistence/RegistrationRepository.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/EventService.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/RegistrationService.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/RegistrationStore.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/ResilientCalls.java`
- `microservices/events-service/src/main/resources/application.yml`
- `microservices/events-service/src/test/java/tn/fst/events/EventsHttpTest.java`
- `microservices/events-service/src/test/java/tn/fst/events/config/ResilientCallsTest.java`
- `microservices/participant-service/pom.xml`
- `microservices/participant-service/src/main/java/tn/fst/participants/ParticipantServiceApplication.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/api/ApiErrors.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/api/ParticipantController.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/api/ParticipantResponse.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/api/ParticipantWriteRequest.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/domain/Participant.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/domain/Tache.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/persistence/ParticipantRepository.java`
- `microservices/participant-service/src/main/java/tn/fst/participants/services/ParticipantService.java`
- `microservices/participant-service/src/main/resources/application.yml`
- `microservices/participant-service/src/test/java/tn/fst/participants/ParticipantHttpTest.java`
- `microservices/scripts/Initialize-BusinessDatabases.ps1`
- `microservices/scripts/Verify-EventsParticipants.ps1`
