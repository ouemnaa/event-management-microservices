# Distributed Feedback, Logistics associations and Statistics

The previous Events/Participant milestone was checkpointed locally as `62fcfd8`. This milestone adds an independently writable Feedback Service, Event-to-Logistics workflows and distributed Statistics composition. Java 17, Spring Boot 4.0.9 and Spring Cloud 2025.1.4 remain unchanged. The monolith, frontend, original databases and CI/cloud deployment tooling are not migrated or modified. No push is performed.

## Architecture and responsibilities

```mermaid
flowchart LR
    User --> Gateway[Gateway :8080]
    Gateway --> Events[Events :8084]
    Gateway --> Participants[Participants :8085]
    Gateway --> Logistics[Logistics :8081]
    Gateway --> Feedback[Feedback :8086]
    Gateway --> Stats[Statistics composition :8087]
    Events -->|identity and batch GETs| Participants
    Events -->|resource and batch GETs| Logistics
    Feedback -->|local eligibility GET| Events
    Feedback -->|identity GET| Participants
    Stats -->|local snapshots| Events
    Stats -->|batch identities and global list| Participants
    Stats -->|batch resources and global list| Logistics
    Stats -->|local batch summaries| Feedback
    Events --> EDB[(events_db)]
    Participants --> PDB[(participants_db)]
    Logistics --> LDB[(logistics_db)]
    Feedback --> FDB[(feedback_db)]
    Config[Config Server :8888] -. configuration .-> Stats
    Config -.-> Feedback
    Eureka[Eureka :8761] -. discovery .-> Stats
    Eureka -.-> Feedback
```

Statistics is a small composition application with **no database**. It is separate because composing in Events would create Events → Feedback → Events calls. Its underlying snapshot and summary APIs are local database reads, avoiding circular composition. The existing Logistics consumer on :8083 remains unchanged.

All business services own separate MySQL schemas/accounts. Cross-domain references are scalar IDs. Events stores resource links but never copies resource records. Feedback stores eventId and participantId without JPA relationships to another service. No migration, dual writes, outbox or new shared-entity library is introduced.

## Feedback rules

The monolith's `FeedbackService`, `EventStatsDTO`, `GlobalStatsDTO`, `EventStatsServiceImpl` and Angular models were inspected before implementation. Preserved rules:

- `note` must be a JSON integer between 1 and 5. Strings, decimal numbers, booleans, null and out-of-range values return 400. JsonNode validation prevents silent numeric coercion.
- Event must exist, Participant must exist, and the Participant must currently be registered for that Event.
- Event end date is inclusive: `dateFin < today` in Africa/Tunis is required. An Event ending today is unfinished.
- One feedback per event/participant, enforced by `uk_feedback_event_participant` in the Feedback database. Concurrent submissions yield one 201 and one 409.
- Optional `commentaire` and server-created Instant timestamp are retained.

Submission calls Events' `/eligibility/{participantId}` once to obtain metadata and registration state. That endpoint performs only local reads. It then verifies Participant identity once. This avoids separately querying Event metadata, registration pages and participant details. Archived Participants still exist, so existing registered identities may submit Feedback, consistent with the original existence rule; archival does not add a new eligibility rejection.

All remote checks complete before opening the local Feedback insert transaction. Remote failures return explicit errors and cannot insert a record. Duplicate detection relies on the unique constraint and saveAndFlush, not a race-prone pre-check. Local read/delete operations use their own transactions.

Consistency is **validation at read time**: registration/date changes between the remote check and local commit are possible. There is no distributed transaction or lock across services. Historical Feedback keeps external IDs even if a registration is later removed. Event-scoped public Feedback reads check Event existence; local batch summaries deliberately do not call Events. Event deletion does not cascade into Feedback. Preserve/reconcile history explicitly if deleting an Event after removing all its associations.

## Logistics ownership, cardinality and deletion

The original unidirectional Event one-to-many logistics mapping generated a unique logistics ID in its join table. The new `event_logistics_link` therefore enforces **one resource belongs to at most one Event**, through unique `logistics_id`. Different resources can belong to the same Event. Duplicate association or assigning the same resource to a second Event returns 409. Removing the first association permits reassignment.

Events verifies the resource through Feign, then locks its local Event row and inserts only the resource ID. Association removal and Event deletion use local transactions. Event deletion is blocked while registrations or logistics links exist. Missing Event/resource/link returns 404; no resource record is copied into events_db.

Reservation remains a property of the Logistics resource: `reserve`, `prixUnit`, `quantite`. Linking does not reserve a resource or allocate stock. Cost is the sum of `prixUnit * quantite` for reserved, non-archived resources. Decimal calculation uses the decimal string representation of the existing Float unit price. Event metadata `cout` remains the independently supplied amount and is not overwritten by this calculation.

Logistics DELETE now archives the identity and releases its reservation (`archived=true`, `reserve=false`). The previous public contract is retained: GET by ID returns 404 after deletion, normal list/reserved-list excludes it, and delete returns 204. Batch lookup includes archived identities so existing Event links remain resolvable, with their price/quantity retained. Archived resources contribute zero reserved cost because they are genuinely unreserved; they still count as linked resources in an Event. Associations must be explicitly removed. This prevents physical deletion from silently orphaning links without a circular Logistics → Events dependency.

Resource update cannot set the managed archived flag. Normal writes require an active identity. Creating/associating/deleting across services is not one atomic transaction; archival can race with validation, but identity retention avoids dangling links.

## New API endpoints

Paths are preserved through Gateway :8080. Direct application ports also work. Existing Logistics, Events, Participants and `/client/**` routes are retained. Legacy `/events/**` is unchanged.

### Feedback :8086

| Method | Path | Meaning |
|---|---|---|
| POST | /api/v1/feedback | Submit; 201 + Location + response |
| GET | /api/v1/feedback/event/{eventId} | Feedback in timestamp/ID order |
| GET | /api/v1/feedback/event/{eventId}/average | eventId, totalFeedbacks, averageRating |
| GET | /api/v1/feedback/event/{eventId}/count | count |
| GET | /api/v1/feedback/summaries?eventIds=1,2 | Local batch summaries; 1-100 IDs |
| DELETE | /api/v1/feedback/{id} | 204; nonexistent Feedback is 404 |

```json
{"eventId":1,"participantId":7,"note":5,"commentaire":"Well organized"}
```

Response: id, eventId, participantId, note, commentaire, date. Empty ratings yield average 0 only after a successful local query. Batch summaries may return zero for arbitrary IDs; composition supplies verified Event IDs. Public event-scoped reads validate Event existence first.

Swagger UI is directly available at `http://localhost:8086/swagger-ui/index.html`; OpenAPI JSON is `/v3/api-docs`. Actuator health and Prometheus are direct `/actuator/health` and `/actuator/prometheus`. Management/docs paths are not automatically exposed as public Gateway routes.

### Events :8084

| Method | Path | Meaning |
|---|---|---|
| GET | /api/v1/events/{id}/eligibility/{participantId} | Local Event metadata plus registered boolean |
| GET | /api/v1/events/snapshots | Local metadata + participantIds + logisticsIds for composition |
| POST | /api/v1/events/{id}/logistics/{resourceId} | Associate an existing resource, 201 |
| GET | /api/v1/events/{id}/logistics | Batch-resolved resources, including archived identities |
| DELETE | /api/v1/events/{id}/logistics/{resourceId} | Remove link, 204 |
| GET | /api/v1/events/{id}/logistics/reserved | Reserved, non-archived associated resources |
| GET | /api/v1/events/{id}/logistics/cost | coutLogistiqueReservee |
| GET | /api/v1/events/logistics/reserved?startFrom=2020-01-01&startTo=2020-01-31 | Reserved resources for Events starting in inclusive range |

### Logistics :8081

`GET /logistics/batch?ids=1,2` retrieves up to 100 resource identities, including archived records. Existing CRUD/cost routes retain their paths. The additional archived field is additive to existing Logistics JSON.

### Statistics :8087

| Method | Path | Meaning |
|---|---|---|
| GET | /api/v1/event-stats | Composite Event list |
| GET | /api/v1/event-stats/{id} | Composite Event detail |
| GET | /api/v1/event-stats/upcoming | Events starting today or later |
| GET | /api/v1/event-stats/between/{from}/{to} | Inclusive start-date filter |
| GET | /api/v1/event-stats/summary | Global dashboard totals |

## Statistics contracts and calculations

Per-Event JSON retains the meaningful Angular EventStats fields: idEvent, description, dateDebut, dateFin, dureeJours, nbParticipants, participantsParTache, nbLogistics, nbLogisticsReservees, coutLogistiqueReservee and averageRating. `nbFeedbacks` is additive. Duration includes both dates. Participant roles remain global per Participant, not per registration. All four task keys appear even at zero. Archived Participants remain identifiable in registration counts and role breakdowns.

Global JSON retains nbEvents, nbEventsAVenir, nbParticipants, nbLogistics, nbLogisticsReservees, tauxReservation, coutTotalLogistiqueReservee and participantsParTache; nbFeedbacks is additive. Participant/Logistics global counts use active public lists. Global reserved cost includes **unassigned** reserved resources, matching the monolith's repository-wide total. It is not the sum of associated Event costs. Reservation percentage is reserved active resources / active resources * 100, or zero for an empty successful list.

The data shape is compatible with existing Angular numeric fields, with additive counts and different URLs. The frontend still calls legacy `/events/event-stats`; its base URL and models have not been migrated. Date semantics follow backend start-date filtering, not the UI's previous end-date-based upcoming labels.

Composition requests one local Event snapshot list, collects distinct Participant/resource IDs, then fetches batches of at most 100. Feedback summaries are likewise batched. There are no per-Event remote metadata/average queries. Global totals use one active Participant list and one active Logistics list. Responses validate requested identities, completeness, types and non-negative values before arithmetic. No unavailable dependency is converted into a zero count/cost/rating. The chosen strategy is an explicit failed response, not a silently partial dashboard. Empty selections need no unrelated dependency calls.

## Resilience and configuration

Feedback and Statistics require Config Server, register with Eureka, use service-name Feign clients and Spring Cloud LoadBalancer, and export Micrometer/Prometheus metrics. New downstream policies use separate named registries per destination, avoiding one dependency opening another's breaker. Event-to-Logistics likewise uses its own logisticsService registry, separate from participantService.

- Retry: 3 total GET attempts, 500 ms between attempts.
- RateLimiter: 5 logical dependency calls per one-second period; zero wait.
- CircuitBreaker: window 10, minimum 5 calls, 50% failure threshold, 10 seconds OPEN, three HALF_OPEN trials.
- Connect/read timeouts: 1 second / 5 seconds per attempt.
- Feign retries, load-balancer retries and nested Feign breaker wrapping are disabled.
- Ordering: RateLimiter → CircuitBreaker → Retry → Feign and response validation.
- Retry network failures and 500/502/503/504 only. HTTP 4xx including Retry-After rejections are not retried.
- Feedback POST, association POST and delete requests are not blindly retried.

Exhausted dependency failures return 503; breaker-open returns 503; quota exhaustion returns 429; invalid/malformed dependency data returns 502. Dependency 404 remains 404. A slow call can require roughly 16 seconds across all attempts. Composition across multiple dependencies can exceed Gateway's 20-second budget during combined failures; it still returns an error, never fabricated data. Limits are per instance and fixed-period, not global rolling windows. More than five batches per dependency within a period can yield 429; there is no hidden unlimited bulk bypass.

## Database provisioning and startup

Extend the previous schema initialization with `-IncludeFeedback`. It remains compatible with the unchanged three-service regression scripts when the switch is omitted. Set MYSQL_ADMIN_PASSWORD and all four business passwords in the current process, using secure prompts. The dedicated accounts are events, participants, logistics and feedback, each with privileges only on its own schema. Use dedicated academic accounts because the initializer resets their direct grants/passwords.

```powershell
# Repository root; use Java 17 and installed MySQL 8 client/server.
function Read-Secret([string]$label) {
    [System.Net.NetworkCredential]::new('', (Read-Host $label -AsSecureString)).Password
}
$env:MYSQL_ADMIN_PASSWORD = Read-Secret 'MySQL administrator password'
$env:EVENTS_DB_PASSWORD = Read-Secret 'Events password'
$env:PARTICIPANTS_DB_PASSWORD = Read-Secret 'Participants password'
$env:LOGISTICS_DB_PASSWORD = Read-Secret 'Logistics password'
$env:FEEDBACK_DB_PASSWORD = Read-Secret 'Feedback password'
.\microservices\scripts\Initialize-BusinessDatabases.ps1 -IncludeFeedback -DatabasePort 3306
Remove-Item Env:MYSQL_ADMIN_PASSWORD
```

Passwords use the initializer's safe 16-128 character alphabet; random hex is supported. No passwords are committed or written to SQL files. Each owning service terminal must have its respective password and database environment variables. Feedback defaults to feedback account / localhost:3306/feedback_db, overridden by FEEDBACK_DB_URL, FEEDBACK_DB_USERNAME, FEEDBACK_DB_PASSWORD. Events and Participants follow their existing variables. Set LOGISTICS_DB_URL explicitly to your Logistics server port; its previous default remains 3307. Config Server path and CONFIG_REPO_LOCATION remain unchanged.

Build all modules from the root, **before starting JARs** (Windows locks running artifacts):

```powershell
$modules = 'config-server','eureka-server','api-gateway','logistics-service','logistics-client','participant-service','events-service','feedback-service','statistics-service'
foreach ($name in $modules) {
    .\mvnw.cmd -B -f "microservices/$name/pom.xml" verify
    if ($LASTEXITCODE -ne 0) { throw "Failed: $name" }
}
```

In separate terminals rooted at the repository, start Config Server then Eureka, then the business applications and Gateway. Set database variables in the owning terminals as described above. Do not inherit a different application's SERVER_PORT.

```powershell
java -jar microservices/config-server/target/config-server-0.0.1-SNAPSHOT.jar
java -jar microservices/eureka-server/target/eureka-server-0.0.1-SNAPSHOT.jar
java -jar microservices/participant-service/target/participant-service-0.0.1-SNAPSHOT.jar
java -jar microservices/events-service/target/events-service-0.0.1-SNAPSHOT.jar
java -jar microservices/logistics-service/target/logistics-service-0.0.1-SNAPSHOT.jar
java -jar microservices/logistics-client/target/logistics-client-0.0.1-SNAPSHOT.jar
java -jar microservices/feedback-service/target/feedback-service-0.0.1-SNAPSHOT.jar
java -jar microservices/statistics-service/target/statistics-service-0.0.1-SNAPSHOT.jar
java -jar microservices/api-gateway/target/api-gateway-0.0.1-SNAPSHOT.jar
```

These are nine separate foreground processes, not commands to paste sequentially into one blocked terminal. No new demo profile is needed. Allow Eureka propagation before Gateway requests.

## Reproducible runtime verification

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-BusinessArchitecture.ps1
# Existing regression scripts, sequentially after the above has cleaned up:
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-EventsParticipants.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-Logistics.ps1
```

The new verifier creates fresh isolated MySQL data on loopback port 13309 under ignored target/business-runtime-TIMESTAMP, with four randomly generated schema-restricted service passwords held in process environment. It verifies cross-schema denials, starts the nine services, creates its own records and performs business, concurrency, outage and restart checks. It never connects to the installed MySQL80 service or monolith database. It stops only its own processes and restores environment variables. Isolated files/results are retained for inspection rather than deleting unrelated records. Optional -MySqlServer and -DatabasePort parameters follow existing scripts.

## Actual verification results

All nine Maven verification commands were executed on 2026-12-08 with Java 17. Final results:

| Module | Tests | Failures / errors / skips | Build |
|---|---:|---|---|
| config-server | 1 | 0 / 0 / 0 | SUCCESS |
| eureka-server | 1 | 0 / 0 / 0 | SUCCESS |
| api-gateway | 3 | 0 / 0 / 0 | SUCCESS |
| logistics-service | 4 | 0 / 0 / 0 | SUCCESS |
| logistics-client | 16 | 0 / 0 / 0 | SUCCESS |
| participant-service | 2 | 0 / 0 / 0 | SUCCESS |
| events-service | 15 | 0 / 0 / 0 | SUCCESS |
| feedback-service | 7 | 0 / 0 / 0 | SUCCESS |
| statistics-service | 4 | 0 / 0 / 0 | SUCCESS |
| Total | 53 | 0 / 0 / 0 | All passed |

Exact command for each module: `.\mvnw.cmd -B -f microservices/<module>/pom.xml verify`. Console logs are `target/<module>-verify.log`; test XML/text reports are in each module's `target/surefire-reports/`. New HTTP tests use actual local HTTP and H2 for persistence, while policy unit tests prove dependency isolation and retries. Full MySQL/Eureka runtime evidence is reported separately below.

The final full business-stack command completed with exit code 0 on 2026-12-08: **53 assertions passed**, using real Eureka/Gateway/OpenFeign calls and MySQL 8.0.40 with four restricted accounts. Raw evidence: [results.json](../target/business-runtime-20261208-214234/results.json); all process logs are in that ignored directory.

| Runtime assertion | Result |
|---|---|
| Four-schema initialization is idempotent | PASS |
| Restricted events account | PASS |
| Restricted participants account | PASS |
| Restricted logistics account | PASS |
| Restricted feedback account | PASS |
| Create /api/v1/events | PASS |
| Create /api/v1/events | PASS |
| Create /api/v1/participants | PASS |
| Create /api/v1/participants | PASS |
| Create /api/v1/participants | PASS |
| Create /api/v1/participants | PASS |
| Register reviewer | PASS |
| Register reviewer | PASS |
| Register reviewer | PASS |
| Register future attendee | PASS |
| Create /logistics | PASS |
| Create /logistics | PASS |
| Create /logistics | PASS |
| Associate existing resource | PASS |
| Associate existing resource | PASS |
| Resource cannot belong to two events | PASS |
| Reserved resource cost is price times quantity | PASS |
| Date range reserved resources | PASS |
| Unfinished event feedback rejected | PASS |
| Unregistered reviewer rejected | PASS |
| Invalid rating 0 rejected | PASS |
| Invalid rating 6 rejected | PASS |
| Invalid rating 2.5 rejected | PASS |
| Invalid rating "5" rejected | PASS |
| Invalid rating null rejected | PASS |
| Invalid rating true rejected | PASS |
| Valid completed-event feedback accepted | PASS |
| Duplicate feedback rejected | PASS |
| Concurrent feedback yields one 201 and one 409 | PASS |
| Average is 4 from exactly two feedbacks | PASS |
| Composite event statistics | PASS |
| Global dashboard includes unassigned reserved logistics | PASS |
| Upcoming distributed view | PASS |
| Participant outage rejects feedback | PASS |
| Participant outage cannot become zero statistics | PASS |
| Composite statistics recovered | PASS |
| Logistics outage cannot fabricate zero cost | PASS |
| Logistics outage fails statistics explicitly | PASS |
| Composite statistics recovered | PASS |
| Feedback outage cannot fabricate zero rating | PASS |
| Composite statistics recovered | PASS |
| Existing Logistics consumer still works | PASS |
| Feedback OpenAPI available | PASS |
| Feedback read after restart exercises dependency metrics | PASS |
| Feedback resilience metrics available | PASS |
| Logistics deletion archives and releases reservation | PASS |
| Archived resource no longer contributes reserved cost | PASS |
| All four databases persist after restart | PASS |

The unchanged Events/Participant runtime regression completed with exit code 0: **42 assertions passed**. Evidence: [results.json](../target/events-participants-runtime-20261208-214528/results.json). The unchanged Logistics runtime regression also completed with exit code 0: **21 assertions passed**. Evidence: [results.json](../target/logistics-runtime-20261208-214747/results.json). Across all three runtime scripts, **116 assertions passed with zero failures**.

Final cleanup verification found no remaining verification listeners on the application or isolated MySQL ports. The existing `MySQL80` service remained running. The monolith, frontend, root build, CI and deployment files were unchanged; the checkpoint is local and no changes were pushed.

## Remaining limitations

Remote eligibility and resource checks are not atomic with local commits. Composition is a set of fresh reads, not a cross-database snapshot. Historical Feedback external IDs are retained; no cross-service deletion cascade is attempted. Archival retains identity/data and is not privacy erasure. Single-node Config/Eureka, no authentication/TLS, development Hibernate schema updates, unpaged whole-dataset snapshots/global lists and per-instance quotas remain academic limitations. Axon/CQRS, frontend migration, Feedback-driven lifecycle locking, cloud infrastructure and durable metrics history are outside this milestone.

## Implementation file inventory

Files changed or created after checkpoint 62fcfd8 (generated target artifacts excluded):

- `docs/MICROSERVICES-FEEDBACK-STATISTICS.md`
- `microservices/config-repo/api-gateway.yml`
- `microservices/config-repo/feedback-service.yml`
- `microservices/config-repo/statistics-service.yml`
- `microservices/config-server/src/test/java/tn/fst/config_server/ConfigServerApplicationTests.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/EventLogisticsController.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/EventViews.java`
- `microservices/events-service/src/main/java/tn/fst/events/api/ParticipantErrors.java`
- `microservices/events-service/src/main/java/tn/fst/events/clients/LogisticsFeignClient.java`
- `microservices/events-service/src/main/java/tn/fst/events/domain/LogisticsLink.java`
- `microservices/events-service/src/main/java/tn/fst/events/persistence/LogisticsLinkRepository.java`
- `microservices/events-service/src/main/java/tn/fst/events/persistence/RegistrationRepository.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/LogisticsAssociations.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/LogisticsStore.java`
- `microservices/events-service/src/main/java/tn/fst/events/services/RegistrationStore.java`
- `microservices/events-service/src/test/java/tn/fst/events/EventsHttpTest.java`
- `microservices/feedback-service/pom.xml`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/FeedbackServiceApplication.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/api/ApiErrors.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/api/DependencyErrors.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/api/FeedbackController.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/api/FeedbackRequest.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/api/FeedbackResponse.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/config/ResilienceConfiguration.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/config/ResilienceProperties.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/domain/Feedback.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/integration/DependencyCalls.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/integration/EventsClient.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/integration/ParticipantsClient.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/persistence/FeedbackRepository.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/services/FeedbackService.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/services/FeedbackStore.java`
- `microservices/feedback-service/src/main/resources/application.yml`
- `microservices/feedback-service/src/test/java/tn/fst/feedback/FeedbackHttpTest.java`
- `microservices/feedback-service/src/test/java/tn/fst/feedback/config/DependencyPolicyTest.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/controllers/LogisticsBatchController.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/entities/Logistics.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/services/LogisticsServiceImpl.java`
- `microservices/scripts/Initialize-BusinessDatabases.ps1`
- `microservices/scripts/Verify-BusinessArchitecture.ps1`
- `microservices/statistics-service/pom.xml`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/StatisticsServiceApplication.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/api/ApiErrors.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/api/DependencyErrors.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/api/StatisticsController.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/config/ResilienceConfiguration.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/config/ResilienceProperties.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/integration/DependencyCalls.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/integration/EventsClient.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/integration/FeedbackClient.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/integration/LogisticsClient.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/integration/ParticipantsClient.java`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/services/StatisticsService.java`
- `microservices/statistics-service/src/main/resources/application.yml`
- `microservices/statistics-service/src/test/java/tn/fst/statistics/StatisticsHttpTest.java`
- `microservices/statistics-service/src/test/java/tn/fst/statistics/config/DependencyPolicyTest.java`

## Development failures corrected

- The first affected Logistics HTTP run returned 400 instead of the expected 404 for an incomplete update request. The new explicit constructor needed the same disabled Jackson-creator annotation as the prior constructor. Corrected; its full test suite subsequently passed.
- Runtime directory `business-runtime-20261208-213557` stopped at registration because a PowerShell helper mixed progress output with returned Participant records. Corrected progress output to Write-Host; no invalid registration was accepted.
- Runtime directory `business-runtime-20261208-213822` reached costs, concurrent feedback, statistics and outage/recovery checks, then stopped at a resilience-metrics assertion after a Feedback restart. The named meters are created by actual dependency calls; the script now first verifies a real Feedback read before checking metrics.

Earlier failed runtime directories remain available for inspection and are not counted as successful verification. Final Maven and runtime results are reported separately above. No tests are silently skipped.
