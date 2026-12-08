# Events CQRS and Event Sourcing with Axon

## Scope and preserved checkpoint

The preceding Feedback/Logistics/Statistics milestone is already preserved by seven focused Conventional Commits, ending at `eed1c88`. No additional empty checkpoint was necessary. Existing monolith, frontend, databases, Gateway contracts and three runtime regression scripts are preserved. Nothing is pushed. CQRS is an explicit `cqrs` profile in Events Service, not an additional business service or a downgrade of the existing stack.

## Verified version choice

Java 17, Spring Boot 4.0.9 and Spring Cloud 2025.1.4 remain unchanged. Axon Framework **4.13.0** is pinned for `axon-spring`, `axon-server-connector` and `axon-test`. Axon Server is pinned to **2025.2.1**; its image digest pulled during verification was `sha256:14a7a9987b76ad4fe886c64230bdc50f3922e6843471ec92c05720bd8617fe12`.

Compatibility evidence checked before adding dependencies:

- [Axon 4.13 official release announcement](https://discuss.axoniq.io/t/axon-framework-release-4-13-0/6606): Java 17 baseline, Spring Boot 4 and Jackson 3 support, connector upgrade to 2025.2.1.
- [Official major release notes](https://docs.axoniq.io/axon-framework-reference/4.13/release-notes/major-releases/): confirms Java 17 and Spring Boot 4 support.
- [Spring integration compatibility table](https://docs.axoniq.io/axon-framework-reference/4.13/spring-boot-integration/): Axon 4.13 supports Boot 4.
- [Axon 5 prerequisites](https://docs.axoniq.io/axon-framework-reference/development/migration/prerequisites/): Java 21 minimum; adopting it would require an unnecessary Java change here.
- [Axon Server Docker instructions](https://docs.axoniq.io/axon-server-installation/developer/docker/): standalone initialization, HTTP/dashboard and gRPC ports.

Actual compilation, tests and real-stack results are recorded below. Compatibility is not inferred solely from annotations. Explicit Axon configuration avoids starter autoconfiguration and activates infrastructure only with the `cqrs` profile. Jackson3Serializer is explicitly selected for events, messages and checkpoint tokens; no XStream default is used. Spring Cloud continues managing the existing discovery/configuration/Feign dependencies.

## Architecture

```mermaid
flowchart LR
    Client --> Gateway[API Gateway]
    Gateway --> Commands[Events CQRS REST commands]
    Commands --> Aggregate[EventAggregate command handlers]
    Aggregate --> Store[Axon Server event store]
    Store --> Projector[Tracking EventProjector]
    Projector --> MySQL[(events_db read model and checkpoints)]
    Gateway --> QueryAPI[Events CQRS REST queries]
    QueryAPI --> QueryHandlers[Axon QueryGateway and QueryHandler]
    QueryHandlers --> MySQL
    QueryAPI -->|history only| Store
    Legacy[Legacy CRUD metadata] -->|legacy-owned only| MySQL
    MySQL --> Workflows[Registrations, Logistics links, eligibility, snapshots]
    Workflows --> Participants[Participant Service]
    Workflows --> Logistics[Logistics Service]
    Feedback[Feedback Service] -->|eligibility| Workflows
    Statistics[Statistics Service] -->|local snapshots| Workflows
```

Axon Server stores immutable domain events and is the source of truth for CQRS metadata. MySQL stores the current projection used by all existing workflows, numeric-to-aggregate mappings, the shared numeric allocator, and durable tracking checkpoints. The event-sourced aggregate is not a JPA entity. Query handlers read MySQL; history reads the actual Axon event store.

## Commands, aggregate and lifecycle

`EventMessages` contains CreateEventCommand, UpdateEventCommand, EventCreatedEvent, EventUpdatedEvent, FindEventQuery and ListEventsQuery. Persisted domain events carry revision `1`. EventAggregate applies domain events only after checking identity, nonblank description of at most 255 characters, required dates, end >= start, and nonnegative cost with at most two fractional and twelve integer digits. These mirror existing request validation. Event-sourcing handlers restore aggregate identity and metadata; replay does not invoke command-side validation against today's state.

There is intentionally no DeleteEventCommand or EventDeletedEvent. CQRS-owned deletion returns 409, even with no links. Existing cross-service historical Feedback references and lifecycle restrictions make deletion an additional coordination policy, not a safe local demonstration. Legacy-owned deletion retains its prior registration/Logistics-link restrictions.

Commands are dispatched through a local Axon command bus to the real event-sourced repository, which commits events through the Axon Server connector. They are not automatically retried. Aggregate updates after an Events process restart load and replay stored events. Optimistic event stream concurrency remains enforced by Axon.

## Identity and staged ownership

No existing record is silently imported, re-keyed, deleted or overwritten. Existing Event rows have null aggregateId and remain legacy-owned. Existing POST `/api/v1/events` continues creating legacy records. Existing PUT remains available only for those records. Creating CQRS records requires the dedicated command endpoint.

New numeric IDs for both paths come from EventIdAllocator. A single row in `event_id_allocator` is locked in a short independent transaction. Allocation advances beyond both its durable counter and the largest existing Event ID. This preserves arbitrary existing numeric references and prevents legacy/CQRS creates from allocating the same ID. The allocator table is initialized without changing any Event metadata. Gaps on failures are expected. This replaces implicit ID generation in Java, while retained MySQL identity columns accept explicit numeric inserts.

CQRS create first reserves `{eventId, aggregateId UUID}` in `cqrs_event_identity`, then sends the command. No Event read row exists until projection. Failed/uncertain commands can leave a reserved identity with no event stream; this is explicit reservation state, not proof of creation. The mapping also permits polling by stable numeric ID. Domain events include both IDs, allowing mapping reconstruction while projecting creation. The projector refuses to overwrite a legacy row or a different aggregate's numeric identity.

The projection adds aggregateId and projectionSequence to `event`. Direct CRUD PUT rejects CQRS-owned rows with 409 and directs callers to the command API. Direct deletion rejects them too, even if the `cqrs` profile is subsequently disabled. Numeric IDs work unchanged for registrations, Logistics associations, Feedback eligibility and statistics snapshots after projection. Metadata cost remains distinct from computed reserved Logistics cost.

## Projection, checkpoints and consistency

EventProjector handles creation/update events in processing group `event-read-model`, using a single-threaded tracking event processor starting at the event store tail (beginning) for a new checkpoint. JdbcTokenStore stores checkpoints in `TokenEntry` in events_db. SpringTransactionManager and SpringDataSourceConnectionProvider share the projection datasource and transaction with JPA writes. An exception propagates to the processor instead of logging and skipping an event; processing retries without advancing the checkpoint for the failed batch.

Each projected row records the last applied aggregate sequence. Same/older deliveries are ignored; creation replay cannot overwrite newer metadata. An update sequence gap or ownership conflict fails the transaction. This makes at-least-once duplicate delivery safe. Existing registration/link data is never replaced by projection.

Successful command responses use **202 Accepted**, with `COMMITTED_PROJECTION_PENDING`, numeric ID, aggregate ID, Location and queryUrl. Event-store commit does not guarantee projection visibility. GET for an allocated but unprojected ID returns 202, Retry-After: 1 and NOT_PROJECTED; unknown/non-CQRS mappings return 404. A failed create reservation can remain unprojected indefinitely: inspect history and status rather than assuming every pending reservation will complete. Query list includes projected CQRS records only; the original list/snapshot APIs include both ownership types.

During an Axon outage, durable MySQL queries remain usable. New commands and event history return explicit 503 errors; they never fall back to direct writes or synthetic history. Event-store commit timeout is five seconds and connection timeout two seconds. A transport failure can leave command outcome uncertain; inspect history before retrying. QueryGateway waits at most five seconds. No distributed transaction spans Axon Server and the read model; the tracking processor provides asynchronous catch-up. Composition remains a set of independent reads.

## REST APIs and Gateway

The existing `/api/v1/events/**` Gateway predicate already covers these routes; no route replacement is needed.

| Method | Endpoint | Success / behavior |
|---|---|---|
| POST | /api/v1/events/cqrs/commands | 202 after create event-store commit |
| PUT | /api/v1/events/cqrs/commands/{numericId} | 202 after update event-store commit |
| GET | /api/v1/events/cqrs/queries | 200 CQRS projection list via @QueryHandler |
| GET | /api/v1/events/cqrs/queries/{numericId} | 200 projection; 202 not projected; 404 unknown identity |
| GET | /api/v1/events/cqrs/queries/{numericId}/history | 200 actual stored domain events, first 1000 entries |
| GET | /api/v1/events/cqrs/status | Connection, processor running and processor error flags |

Command request JSON retains description, dateDebut, dateFin and cout. Bean validation handles malformed/missing fields with 400; aggregate validation also rejects invalid metadata. History includes the stored event identifier, sequence, timestamp, type and payload, not synthesized current-state snapshots. The demo endpoint has a 1000-event cap and no pagination yet. Full health/readiness is separate from the CQRS status endpoint; ordinary Actuator health alone does not prove Axon connectivity.

## Docker and startup

Use Java 17, MySQL 8 and Docker Desktop with the Linux engine running. Provision four dedicated database accounts as described in [the preceding milestone](MICROSERVICES-FEEDBACK-STATISTICS.md). No credentials are embedded in Compose. Axon is bound to loopback, initialized standalone and persists control data and events in separate named volumes. The development standalone configuration is unauthenticated; keep it local.

```powershell
docker compose -p events-axon -f microservices/infrastructure/axon/compose.yml config --quiet
docker compose -p events-axon -f microservices/infrastructure/axon/compose.yml up -d --wait --wait-timeout 120
Invoke-RestMethod http://localhost:8024/actuator/health
# Dashboard: http://localhost:8024
```

AXON_HTTP_PORT (default 8024) and AXON_GRPC_PORT (default 8124) configure host ports. The gRPC listening/advertised port follows AXON_GRPC_PORT. AXON_SERVERS, AXON_CONTEXT and optional AXON_TOKEN configure the Events client through Config Server. Defaults are localhost:8124, default context and no token. This Compose file is for local host applications, advertising localhost.

Build before starting Java processes, to avoid Windows JAR locks:

```powershell
$modules='config-server','eureka-server','api-gateway','logistics-service','logistics-client','participant-service','events-service','feedback-service','statistics-service'
foreach($module in $modules){
  .\mvnw.cmd -B -f "microservices/$module/pom.xml" verify
  if($LASTEXITCODE -ne 0){throw "Failed: $module"}
}
```

Start Config Server, Eureka, all existing applications and Gateway in their own terminals using the previous milestone's commands. Start Events with its database password set in its own terminal:

```powershell
$env:AXON_SERVERS='localhost:8124'
java -jar microservices/events-service/target/events-service-0.0.1-SNAPSHOT.jar --spring.profiles.active=cqrs
Invoke-RestMethod http://localhost:8084/api/v1/events/cqrs/status
```

Without `cqrs`, the original CRUD service works without Axon. Do not run two Events processes on the same port. Stop the demonstration Axon project while retaining both volumes:

```powershell
docker compose -p events-axon -f microservices/infrastructure/axon/compose.yml stop
docker compose -p events-axon -f microservices/infrastructure/axon/compose.yml up -d --wait --wait-timeout 120
```

No volume deletion, pruning or cleanup of unrelated Docker resources is performed.

## Tests and real runtime verification

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-CQRS.ps1
```

The script uses a unique Compose project and persistent volumes, fresh isolated native MySQL on 13310, randomly generated in-memory credentials and all relevant business services. Gateway uses 18080 and Logistics 18081 to avoid unrelated WSL listeners discovered on 8080/8081. Other service ports follow existing conventions. It polls eventual projection, verifies history, cross-service workflows, restart reconstruction, Axon outage/recovery and volume persistence. It stops only owned Java/MySQL processes and its own Compose project; isolated data/logs and volumes remain for inspection. It never connects to the monolith database.

The three checked-in business regression scripts remain unchanged. Because unrelated WSL services occupy 8080/8081 on this workstation, regression execution uses temporary copies under ignored `target/cqrs-regression-scripts`, changing only ports 8080/8081/8082 to 18080/18081/18082 and resolving PSScriptRoot to the original scripts directory. All business assertions and database isolation logic are retained. Reproduce the same adaptation from the repository root, after CQRS verification has stopped its processes:

```powershell
$scriptRoot=(Resolve-Path microservices/scripts).Path
$output=Join-Path (Get-Location) 'target/cqrs-regression-scripts'
New-Item -ItemType Directory -Force $output | Out-Null
foreach($name in 'Verify-Logistics.ps1','Verify-EventsParticipants.ps1','Verify-BusinessArchitecture.ps1'){
  $text=Get-Content (Join-Path $scriptRoot $name) -Raw
  $text=$text.Replace('$PSScriptRoot',"'"+$scriptRoot.Replace("'","''")+"'")
  foreach($port in 8080,8081,8082){$text=$text.Replace([string]$port,[string]($port+10000))}
  $copy=Join-Path $output $name
  Set-Content -Path $copy -Value $text -Encoding UTF8
  powershell -NoProfile -ExecutionPolicy Bypass -File $copy
  if($LASTEXITCODE -ne 0){throw "Failed: $name"}
}
```

On a workstation with the normal ports free, run the original scripts directly instead. Do not stop unrelated services to make the verifier pass.

All nine Maven `verify` commands completed successfully on 2026-12-08. Events initially passed 29 tests; after adding one additional preexisting-ID allocation test, its final `test` run passed all 30. Across the final microservice suites, **68 tests passed with zero failures, errors or skips**.

| Module | Final tests | Result |
|---|---:|---|
| config-server | 1 | PASS |
| eureka-server | 1 | PASS |
| api-gateway | 3 | PASS |
| logistics-service | 4 | PASS |
| logistics-client | 16 | PASS |
| participant-service | 2 | PASS |
| events-service | 30 | PASS |
| feedback-service | 7 | PASS |
| statistics-service | 4 | PASS |
| original monolith (`.\mvnw.cmd -B test`) | 170 | PASS |

Including the unchanged monolith, **238 Maven tests passed, zero failures/errors/skips**. Its test properties use H2, so this check did not connect to the monolith MySQL database. Evidence: `target/monolith-cqrs-regression.log`. The original H2 suite logs database-already-closed warnings during JVM shutdown; Maven/Surefire still report zero test errors. No monolith files were changed to suppress those existing cleanup warnings.

Maven evidence is in ignored `target/*-cqrs-verify.log` and `target/events-cqrs-final-test.log`; Surefire XML is in each module's target directory. Aggregate fixtures cover commands, invalid metadata, generated events and reconstruction. Persistence tests exercise duplicate/older delivery, ordering failures, ownership conflicts, local query handlers, preexisting numeric IDs and integration records. A real CQRS-profile HTTP test boots the explicit Axon infrastructure against an unavailable endpoint, proving fail-closed writes and usable MySQL queries.

The final CQRS runtime command completed with exit code 0: **32 assertions passed, zero failures**, against real Axon Server 2025.2.1 in Docker, MySQL 8.0.40, Eureka, Gateway and business services. Evidence: [results.json](../target/cqrs-runtime-20261208-222130/results.json). Axon logs and all application logs are retained in that ignored directory. The verification-owned Compose project is `cqrs-verify-20261208222130`; it was stopped after the run, retaining its volumes.

| CQRS runtime behavior | Result |
|---|---|
| Docker readiness, Axon connection, four restricted schemas | PASS |
| Create/update commands through Gateway and projected numeric IDs | PASS |
| Actual stored creation/update event history | PASS |
| Invalid commands, blocked CRUD overwrite, deferred deletion | PASS |
| Participant registration and Logistics association | PASS |
| Feedback eligibility and accepted Feedback | PASS |
| Distributed statistics with real counts, cost and rating | PASS |
| Events restart preserves read model and reconstructs aggregate | PASS |
| Axon outage rejects commands/history while queries remain usable | PASS |
| Axon restart retains history on the same persistent volumes | PASS |
| Reconnection, successful commands, resumed projection and list query | PASS |

Preexisting runtime regressions use the documented port adaptation, with all original assertions retained:

| Regression | Assertions | Result / evidence |
|---|---:|---|
| Logistics | 21 | PASS; [results.json](../target/logistics-runtime-20261208-222605/results.json) |
| Events/Participants | 42 | PASS; [results.json](../target/events-participants-runtime-20261208-222905/results.json) |
| Full business architecture | 53 | PASS; [results.json](../target/business-runtime-20261208-223121/results.json) |

All four final runtime commands completed with exit code 0: **148 assertions passed, zero failures** (32 CQRS + 21 Logistics + 42 Events/Participants + 53 business). Earlier failed CQRS attempts are not included in that successful total. No assertions were removed from the original regression scripts.

Final host cleanup checks found zero listeners on verification application, Axon and isolated MySQL ports; the existing `MySQL80` service remained running. Each verifier completed its owned-process cleanup, and the CQRS verifier's Compose stop command succeeded. A separate post-run `docker ps` inventory returned HTTP 500 twice from the local Docker Desktop engine, so that final inventory is **not counted as a passed check**. No global Docker reset or unrelated service shutdown was attempted. This remaining local Docker inventory issue occurred after the successful real Axon restart/recovery verification; use the retained stop logs and closed-port check as cleanup evidence.

Implementation checkpoint commits are `1239586` (`feat(events)`), `3a107b7` (`chore(axon)`) and `d994f1c` (`test(cqrs)`). Documentation is committed separately with a `docs(microservices)` message. Credentials, logs, build artifacts and temporary regression copies are excluded. Nothing is pushed.

Development failures are retained separately from final successful runs:

- Initial compilation found an incorrect ProcessingGroup import and a missing TimeUnit argument in the checkpoint claim interval; both were corrected.
- Runtime `cqrs-runtime-20261208-221036` stopped at a port availability precheck. Unrelated WSL services were left running and verification ports were changed.
- Runtime `cqrs-runtime-20261208-221151` exposed a required snapshot filter missing from manual Axon event-store configuration. Snapshot filter/upcaster wiring was corrected, and a CQRS-profile startup test was added.
- Runtime `cqrs-runtime-20261208-221650` successfully created, updated, projected and retrieved both actual stored events, then failed a PowerShell assertion because its array wrapper counted the history array as one item. The verifier was corrected to count the deserialized array directly.
- Runtime `cqrs-runtime-20261208-221852` passed cross-service workflows, Events restart/reconstruction and Axon outage checks, then stopped because the installed Compose version does not support `start --wait`. Restart now uses supported `up -d --wait`, retaining the existing container volumes.

## Files and remaining limits

New implementation lives in `microservices/events-service/src/main/java/tn/fst/events/cqrs/`: messages, aggregate, identity entity/repository, allocator, projector, explicit Axon configuration and REST controller. Aggregate/projector tests live in the matching test package. Existing Event entity, EventService, RegistrationStore, Events pom and Config Server's events-service.yml are the integration changes. Docker configuration is `microservices/infrastructure/axon/compose.yml`; runtime verification is `microservices/scripts/Verify-CQRS.ps1`.

Legacy metadata is not automatically event sourced. CQRS deletion is deferred. Failed command reservations can leave gaps/pending identities. MySQL allocator/mapping/read model and Axon volumes require coordinated backups; deleting checkpoints or rebuilding projections is an administrative recovery procedure, not an automatic destructive endpoint. No replay/reset REST API is exposed. A fresh read model must preserve numeric ID allocations and dependent association tables. History is capped at 1000 events. No snapshots, event upcasters beyond revision tagging, authentication, frontend migration, full Grafana/Zipkin infrastructure or cloud changes are included.
