# Logistics microservice vertical slice

## Architecture and scope

This slice preserves the monolith and its database. It does not extract Event, Participant or Feedback. The five Maven applications retain Java 17, Spring Boot 4.0.9 and Spring Cloud 2025.1.4. They are independent builds, not modules of the monolith's Maven project.

```mermaid
flowchart LR
    User --> Gateway[API Gateway :8080]
    Gateway -->|/logistics and /instance| Provider[Logistics Service :8081 and :8082]
    Gateway -->|/client/**| Consumer[Logistics consumer facade :8083]
    Consumer -->|OpenFeign + Spring Cloud LoadBalancer| Provider
    Provider --> DB[(MySQL logistics_db)]
    Config[Native Config Server :8888] -. shared and application configuration .-> Gateway
    Config -.-> Consumer
    Config -.-> Provider
    Eureka[Eureka :8761] -. registration and discovery .-> Gateway
    Eureka -.-> Consumer
    Eureka -.-> Provider
```

`logistics-client` is a read-only consumer/facade used to demonstrate synchronous communication and resilience. It is not a separate business bounded context and owns no database. Both provider instances share **the Logistics Service's** database. They never use the monolith datasource.

| Application | Name | Default port | Config Server client | Eureka client |
|---|---|---:|---|---|
| Config Server | config-server | 8888 | No, local native bootstrap | No |
| Eureka | eureka-server | 8761 | No, local bootstrap | Neither registers itself nor fetches registry |
| Gateway | api-gateway | 8080 | Required | Registers and fetches registry |
| Provider | logistics-service | 8081 | Required | Registers and fetches registry |
| Consumer facade | logistics-client | 8083 | Required | Registers and fetches registry |

## Audit of the imported prototype

The initial provider already supported create, update, delete, find, list, reserved-only list and `prixUnit * quantite` cost. The consumer used `@FeignClient(name="logistics-service")` for normal reads. The infrastructure had the intended ports and native Config Server repository support.

Problems found before modification:

- Consumer applications used optional Config Server imports, so missing configuration could silently change behavior/ports.
- Database configuration contained root/root credentials; the deliberate bad URL was hardcoded to localhost:9999.
- Gateway discovery locator exposed every discovered service rather than an explicit supported API.
- Feign circuit-breaker wrapping and annotation-based fallbacks overlapped with Retry. A fallback could hide the exception from an outer retry.
- Retry applied to every exception, including business failures; invalid DTO checks only existed on a demo path.
- Fallbacks manufactured successful-looking logistics records with zero prices.
- The configured TimeLimiter had no matching asynchronous operation. Synchronous Feign needs socket/connect timeouts.
- Fault endpoints were available without a profile. Actuator exposed all endpoints.
- Each module had only a startup test; these did not prove discovery, resilience or load balancing.
- The unused create DTO had a description constraint, but provider controllers accepted entities without invoking it.

The Config Server default was already made portable by the prior integration. Its behavior is retained and verified here. The historical `logistics-client.yml.bak` is not loaded by Config Server and is not an active configuration file.

## Configuration flow

Start Config Server from the **repository root**. Its default native repository is `file:./microservices/config-repo`. Override with `CONFIG_REPO_LOCATION`, for example `file:///C:/my-config/`. A request to `/logistics-client/default` returns both `application.yml` (shared discovery/observability) and `logistics-client.yml`.

Gateway, provider and consumer have a required `configserver:` import. Set `CONFIG_SERVER_URL` if Config Server is elsewhere. Missing Config Server should fail startup, rather than silently starting with defaults. Configuration is read at startup; restart the affected application after editing it. No refresh/bus mechanism is added.

| Variable | Meaning/default |
|---|---|
| CONFIG_SERVER_URL | http://localhost:8888 |
| CONFIG_REPO_LOCATION | Config Server native repository, relative to its working directory |
| EUREKA_URL | http://localhost:8761/eureka/ |
| SERVICE_IP | Advertised address; default 127.0.0.1 for this local slice |
| SERVER_PORT | Override the current application's default port |
| LOGISTICS_DB_URL | Logistics-only JDBC URL, default localhost:3307/logistics_db |
| LOGISTICS_DB_USERNAME | Default logistics |
| LOGISTICS_DB_PASSWORD | Required secret; no committed password |
| SPRING_PROFILES_ACTIVE | Enable demo only for provider and consumer when demonstrating faults |
| DEMO_NETWORK_URL | Demo-only unreachable destination; default http://127.0.0.1:1 |

Eureka instance IDs include application name and port. Registry fetching and lease renewal occur every 5 seconds, with a 15-second lease for this local demonstration. Eureka's server cache and self-preservation mean removal is not instantaneous; allow registry propagation. Service liveness and database health are different concerns. A provider can remain discoverable while its database is down; its API then returns 503.

## Database ownership

Use a separate schema and account for Logistics. Provision the schema/account with your MySQL administrator (replace the placeholder with your own password), then set environment variables in each provider terminal:

```sql
CREATE DATABASE IF NOT EXISTS logistics_db;
CREATE USER IF NOT EXISTS 'logistics'@'localhost' IDENTIFIED BY '<your-local-password>';
GRANT ALL PRIVILEGES ON logistics_db.* TO 'logistics'@'localhost';
```

This account has access only to the Logistics schema. The runtime verification script below provisions its own disposable database automatically instead.

```powershell
$env:LOGISTICS_DB_URL = 'jdbc:mysql://localhost:3306/logistics_db?connectTimeout=1000&socketTimeout=3000'
$env:LOGISTICS_DB_USERNAME = 'logistics'
# Enter the password without committing it or putting it in command history.
$secure = Read-Host 'Logistics database password' -AsSecureString
$credential = [System.Net.NetworkCredential]::new('', $secure)
$env:LOGISTICS_DB_PASSWORD = $credential.Password
```

Both provider instances must use these same variables. Do not point these at `eventsProject` or `eventsdb`. The JDBC URL default can create `logistics_db` if the account has permission; account provisioning remains explicit. Hikari waits at most 2 seconds for a connection. JDBC connect/socket timeouts limit database/network waits. Hibernate `ddl-auto=update` is retained for development, not a production schema migration strategy.

## Gateway routes and APIs

Routes are explicit, use `lb://` discovery URIs and preserve paths. There is no `/events` context prefix in the microservices.

| Public Gateway path | Destination | Behavior |
|---|---|---|
| /logistics and /logistics/** | lb://logistics-service | Existing provider REST API |
| /instance | lb://logistics-service | Actual provider port |
| /client/** | lb://logistics-client | Feign consumer, including demo routes only when enabled |

Provider endpoints, available directly on 8081/8082 or through 8080:

| Method | Path | Success |
|---|---|---|
| POST | /logistics | 201 and created logistics JSON |
| PUT | /logistics | 200 and updated logistics JSON; idLog required |
| DELETE | /logistics/{id} | 204 |
| GET | /logistics | 200 and list |
| GET | /logistics/{id} | 200 and logistics JSON |
| GET | /logistics/reserved | 200 and reserved list |
| GET | /logistics/{id}/cout | 200 and numeric total |
| GET | /instance | Actual serving provider port |

Missing entities return 404. Empty descriptions, negative/nonfinite prices and negative quantities return 400. Updating a missing ID returns 404. Zero quantity/price remain allowed. JSON field names and the existing float cost formula are preserved. Jackson's all-arguments Lombok constructor is excluded from JSON creation so omitted primitive fields retain their previous defaults.

Consumer endpoints:

- `GET /client/logistics/{id}`: real Feign read, validated DTO, resilient fallback on failure.
- `GET /client/instance`: actual Feign call to provider `/instance`, useful for load-balancing evidence.
- Demo only: `/client/faults/slow`, `/client/faults/corrupted`, `/client/faults/bad-url`, `/client/demo/state`.

The Gateway returns structured 503 errors when a discovery target/connection is unavailable. Provider business statuses and consumer fallback statuses pass through unchanged. Health and Prometheus endpoints are available **directly** on the relevant application port; they are not public Gateway routes. Eureka dashboard: `http://localhost:8761/`.

## OpenFeign and resilience

Normal Feign calls specify a service name, with no fixed URL. Spring Cloud LoadBalancer selects a Eureka instance. Explicit LoadBalancer dependencies are present on Gateway and consumer. Feign and load-balancer retries are disabled to prevent hidden extra attempts.

The policy is implemented with Resilience4j core decorators, avoiding Boot 3 annotation auto-configuration inside Boot 4. The policy is shared by normal reads, instance calls and demo calls:

```text
Incoming logical call
  -> RateLimiter (one permit)
    -> CircuitBreaker (one logical-call result)
      -> Retry (up to three physical HTTP attempts)
        -> Feign + DTO validation
  -> HTTP error/fallback mapping after policy execution
```

This explicit ordering follows the [Resilience4j decorator API](https://resilience4j.readme.io/docs/getting-started). Feign's explicit `Retryer.NEVER_RETRY` and the LoadBalancer dependency follow the [Spring Cloud OpenFeign documentation](https://docs.spring.io/spring-cloud-openfeign/reference/spring-cloud-openfeign.html).

Policy values are bound from `logistics.resilience` in Config Server:

| Mechanism | Settings |
|---|---|
| Retry | 3 total attempts, 500 ms between attempts |
| Retry selection | Feign network/timeout errors and HTTP 500, 502, 503, 504 |
| No retry | HTTP 4xx, invalid DTO, rate rejection, open circuit |
| RateLimiter | 5 logical calls per 1-second refresh period; timeout 0, immediate 429 |
| CircuitBreaker | Count window 10, minimum 5, failure threshold 50%, OPEN for 10 seconds |
| HALF_OPEN | 3 trial logical calls; closed after successful trials |
| Feign timeout | Connect 1000 ms; read 5000 ms per attempt |

The breaker counts logical operations after retries, not each HTTP attempt. The demo attempt counter measures Feign invocations; an invocation can fail before opening a socket when discovery has no available instance. Business 4xx errors are ignored by the breaker. Invalid downstream data counts as a failure, but is not retried. Rate limiting is local to one consumer instance, and fixed-period limiting can permit bursts across refresh boundaries. It is not a global rolling-second quota. The breaker is shared across calls to this dependency, including demo faults; restart the consumer between demonstrations if a clean state is needed.

A slow logical call can take about **16 seconds** (three 5-second read timeouts plus two 500 ms waits). The 5-second threshold is per downstream attempt, not a 5-second total request budget. Gateway allows 20 seconds so the consumer can return its own timeout fallback. The unused asynchronous TimeLimiter setting was removed.

Fallbacks are honest HTTP errors rather than invented successful records:

| Status | code | Meaning |
|---:|---|---|
| 429 | RATE_LIMITED | Local rate limit, Retry-After: 1 |
| 502 | INVALID_DOWNSTREAM_RESPONSE | Null, malformed, incomplete, mismatched-ID, negative or nonfinite logistics data |
| 503 | DOWNSTREAM_UNAVAILABLE | Exhausted retries after network/provider/database failure |
| 503 | CIRCUIT_OPEN | No physical downstream call attempted |
| 504 | DOWNSTREAM_TIMEOUT | Downstream read/connect timeout exhausted |
| Original 4xx | DOWNSTREAM_REJECTED | Business rejection; degraded=false |

Fallback JSON includes `code`, `message`, `degraded`. Successful responses retain the logistics DTO. Provider database failures, including JPA transaction-start connection failures, return 503 with `DATABASE_UNAVAILABLE`; SQL exceptions and credentials are not exposed to callers. Metrics for retries, rate limiter and circuit breaker are bound to Micrometer and exposed at consumer `/actuator/prometheus`.

## Build and start from Windows PowerShell

All commands below start in the repository root. Use Java 17 (`java -version`). Maven wrappers inside imported modules are not required; the root wrapper accepts each separate POM.

```powershell
$modules = 'config-server','eureka-server','api-gateway','logistics-service','logistics-client'
foreach ($module in $modules) {
    .\mvnw.cmd -B -f "microservices/$module/pom.xml" verify
    if ($LASTEXITCODE -ne 0) { throw "Verification failed: $module" }
}
```

Use a separate PowerShell terminal for each process. Keep every terminal's working directory at the repository root. Stop running JARs before rebuilding them: Windows locks an executable JAR while its process is running. Set database variables in both provider terminals as shown above.

```powershell
# Terminal 1
java -jar microservices/config-server/target/config-server-0.0.1-SNAPSHOT.jar
# Check this before starting consumers:
Invoke-RestMethod http://localhost:8888/logistics-service/default

# Terminal 2
java -jar microservices/eureka-server/target/eureka-server-0.0.1-SNAPSHOT.jar

# Terminal 3: set LOGISTICS_DB_* here first
$env:SERVER_PORT = '8081'
# Optional, only for failure demonstrations:
$env:SPRING_PROFILES_ACTIVE = 'demo'
java -jar microservices/logistics-service/target/logistics-service-0.0.1-SNAPSHOT.jar

# Terminal 4: set the SAME LOGISTICS_DB_* here first
$env:SERVER_PORT = '8082'
$env:SPRING_PROFILES_ACTIVE = 'demo'
java -jar microservices/logistics-service/target/logistics-service-0.0.1-SNAPSHOT.jar

# Terminal 5
$env:SPRING_PROFILES_ACTIVE = 'demo'
java -jar microservices/logistics-client/target/logistics-client-0.0.1-SNAPSHOT.jar

# Terminal 6
java -jar microservices/api-gateway/target/api-gateway-0.0.1-SNAPSHOT.jar
```

Do not inherit `SERVER_PORT` from another application's terminal. For normal operation, omit `SPRING_PROFILES_ACTIVE=demo`. Fault routes then return 404. Config Server and Eureka need no demo profile. Stop applications with Ctrl+C in their own terminal; do not stop unrelated Java/MySQL processes.

### Example requests

```powershell
$json = @{ description='Chairs'; reserve=$true; prixUnit=2.5; quantite=4 } | ConvertTo-Json
$item = Invoke-RestMethod http://localhost:8080/logistics -Method Post -ContentType application/json -Body $json
$id = $item.idLog
Invoke-RestMethod "http://localhost:8080/logistics/$id/cout"       # 10.0
Invoke-RestMethod "http://localhost:8080/client/logistics/$id"     # same logistics via Feign
Invoke-RestMethod http://localhost:8081/actuator/health             # status UP
Invoke-RestMethod http://localhost:8083/client/demo/state           # demo: attempts and breaker transitions
```

## Failure demonstrations and recovery

Enable `demo` on providers and consumer. Healthy normal operations use the same policy as fault calls. `Invoke-RestMethod` throws on non-2xx in Windows PowerShell; inspect `$_` in a `catch` block or use `curl.exe -i` to see status/body. Allow at least 1.1 seconds between demonstrations to avoid rate-limit interference.

| Scenario | Trigger | Detection and expected response | Recovery |
|---|---|---|---|
| Provider unavailable | Stop both provider terminals; GET consumer logistics | Feign connection error or discovery 503; 3 attempts; fallback 503. Repeated failed logical calls open breaker, then CIRCUIT_OPEN without HTTP attempts | Restart providers, allow Eureka propagation and 10 seconds OPEN; 3 successful trials close circuit |
| Latency >5 seconds | GET `/client/faults/slow` | Provider sleeps 6 seconds; Feign read timeout at 5 seconds; 3 attempts; 504 after roughly 16 seconds | Normal provider reads work; if breaker opened, wait and complete trials |
| Incorrect response | GET `/client/faults/corrupted` | Provider intentionally sends negative price/quantity; same validator as real getById detects it; one attempt; 502 | Use valid provider data; invalid responses count toward breaker |
| Network failure | GET `/client/faults/bad-url` | Demo-only Feign target defaults to unused loopback port 1; 3 attempts; 503 | Use normal discovered endpoint; remove network fault; wait/trial if open |
| Database unavailable | Stop ONLY a dedicated test database, then GET normal consumer logistics | Provider catches real DataAccessException -> 503 DATABASE_UNAVAILABLE; consumer retries 3 times then returns 503 | Restart that database; Hikari reconnects; breaker trials recover; data remains |

Demo URLs work directly on consumer port 8083 and through Gateway port 8080. Provider fault URLs are direct-only, intentionally absent from Gateway's public provider routes. Never stop a shared database just to demonstrate an outage.

Rate limiter: send a rapid burst of normal `/client/logistics/{id}` requests; beyond the 5 available permits in a refresh period, responses are 429. Circuit history and Feign invocation count are read-only at `/client/demo/state`; there is no public reset/force-open endpoint.

## Load balancing

Both providers must appear under `LOGISTICS-SERVICE` in Eureka, with instance IDs ending in `:8081` and `:8082`. They use the same schema and application name. Client calls `/instance` through Feign; the response reports the selected server's port, not an alternator in the consumer.

```powershell
Invoke-WebRequest http://localhost:8761/eureka/apps/LOGISTICS-SERVICE -UseBasicParsing
1..8 | ForEach-Object {
    Invoke-RestMethod http://localhost:8080/client/instance
    Start-Sleep -Milliseconds 1100
}
```

Expect responses containing both 8081 and 8082, after registration/cache propagation. The exact first server is not specified. Spring Cloud's round-robin selection is exercised through actual discovery and HTTP.

## Automated runtime verification

After building all modules, run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-Logistics.ps1
# If MySQL binaries are elsewhere:
# ... -MySqlServer 'D:\MySQL\bin\mysqld.exe' -DatabasePort 13307
```

This script requires local MySQL 8 server binaries but no Docker daemon or shared-database password. It creates a fresh, isolated loopback-only MySQL data directory under `target/logistics-runtime-<timestamp>`, using port 13307. It refuses occupied application ports. The disposable database uses an empty-password local root solely for this isolated demonstration. Normal application defaults still require LOGISTICS_DB_PASSWORD.

The script launches Config Server, Eureka, Gateway, consumer and two providers; creates real data; checks two-instance registration and Feign distribution; exercises business errors, all five failure scenarios, rate limiting, open-circuit rejection and recovery; restarts only its dedicated MySQL process; checks persistence and Prometheus metrics. A `finally` block stops only the processes it created. Logs, database files and `results.json` remain in `target/` for inspection. It does not alter the installed MySQL80 service or any monolith schema.

## Tests and remaining limitations

Maven verification runs all tests (no skipped tests): Config Server 1, Eureka 1, Gateway 3, provider 4, consumer 16: **25 tests**. HTTP tests use real local HTTP servers, H2 for provider persistence, and a deterministic discovery fixture for Gateway. Consumer tests prove three attempts and 500 ms spacing, business-error exclusion, limiter rejection/refresh, OPEN/HALF_OPEN/CLOSED transitions, real Feign decoding/timeouts, invalid-data detection, fallback status and demo isolation. These do not substitute for runtime MySQL/Eureka evidence.

Runtime results were recorded from the complete script; see the verification evidence below.

Limitations: local demonstration addresses, no authentication/TLS added, no global rate limiter, fixed-period quota, synchronous per-attempt timeouts, development Hibernate schema management, single Config Server/Eureka, and no durable metrics history. Zipkin, Prometheus/Grafana deployment changes, Axon/CQRS and additional business-service extractions are outside this task. Existing Jenkins, CI, platform and monolith code/configuration remain untouched. No push or branch rewrite is performed.

## Verification evidence

Final verification on 2026-12-06 used Java 17.0.20.1, native MySQL 8.0.40 and the five built Spring Boot applications. Two real provider processes served ports 8081/8082. The command below completed with exit code 0:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-Logistics.ps1
```

All 21 runtime assertions passed. A post-run listener check found zero listeners on ports 8888, 8761, 8080 through 8083 and 13307. The existing MySQL80 Windows service remained Running. Full raw evidence and per-process logs are retained locally at `target/logistics-runtime-20261206-142432/`, including [results.json](../target/logistics-runtime-20261206-142432/results.json). This generated directory is ignored by Git; rerun the script to reproduce it.

| Runtime assertion | Result |
|---|---|
| Config Server serves repository from root working directory | PASS |
| Both service instances registered in Eureka | PASS |
| Create through Gateway with real MySQL | PASS |
| Reserved logistics cost | PASS |
| Actual Feign discovery load balancing reaches both ports | PASS |
| Business 404 is not retried | PASS |
| Incorrect response is detected without retry | PASS |
| Network failure retries exactly three attempts | PASS |
| Over-five-second responses time out and retry | PASS |
| Burst calls receive HTTP 429 | PASS |
| Gateway reports downstream outage as structured 503 | PASS |
| Service outage opens circuit | PASS |
| Open circuit prevents network attempts | PASS |
| Circuit recovered to CLOSED | PASS |
| Isolated MySQL port is closed before outage requests | PASS |
| Real MySQL outage gives provider 503 | PASS |
| Database outage retries and returns fallback | PASS |
| Circuit recovered to CLOSED | PASS |
| Circuit transition history includes HALF_OPEN | PASS |
| Data survives independent MySQL restart | PASS |
| Prometheus exposes resilience metrics | PASS |

The three-attempt latency demonstration took approximately 16.07 seconds. Observed provider identities included `logistics-service sur le port 8081` and `logistics-service sur le port 8082`.

Final Maven commands and results (all executed, no test skips):

| Command from repository root | Tests | Result |
|---|---:|---|
| `.\mvnw.cmd -B -f microservices/config-server/pom.xml verify` | 1 | BUILD SUCCESS; no failures/errors/skips |
| `.\mvnw.cmd -B -f microservices/eureka-server/pom.xml verify` | 1 | BUILD SUCCESS; no failures/errors/skips |
| `.\mvnw.cmd -B -f microservices/api-gateway/pom.xml verify` | 3 | BUILD SUCCESS; no failures/errors/skips |
| `.\mvnw.cmd -B -f microservices/logistics-service/pom.xml verify` | 4 | BUILD SUCCESS; no failures/errors/skips |
| `.\mvnw.cmd -B -f microservices/logistics-client/pom.xml verify` | 16 | BUILD SUCCESS; no failures/errors/skips |

Maven console logs are `target/<module>-verify.log`; XML/text reports are under each module's `target/surefire-reports/`. Earlier failed development runs remain in their timestamped directories and are not counted as successful runtime verification.

Still manual: provisioning credentials for an existing/shared MySQL server, running across different hosts/containers with SERVICE_IP/EUREKA_URL/CONFIG_SERVER_URL overrides, and long-duration load/production operation. Docker was not used because its daemon was unavailable. No CI/cloud infrastructure was applied.

## Files created or modified

The implementation is limited to these files (plus generated, ignored target reports/logs):

- `docs/DEVELOP-INTEGRATION.md`
- `docs/MICROSERVICES-LOGISTICS.md`
- `microservices/api-gateway/pom.xml`
- `microservices/api-gateway/src/main/java/tn/fst/gateway/GatewayErrors.java`
- `microservices/api-gateway/src/main/resources/application.yml`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/ApiGatewayApplicationTests.java`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/GatewayRoutingTest.java`
- `microservices/config-repo/api-gateway.yml`
- `microservices/config-repo/application.yml`
- `microservices/config-repo/logistics-client.yml`
- `microservices/config-repo/logistics-service.yml`
- `microservices/config-server/src/test/java/tn/fst/config_server/ConfigServerApplicationTests.java`
- `microservices/eureka-server/src/test/java/tn/fst/eurekaserver/EurekaServerApplicationTests.java`
- `microservices/logistics-client/pom.xml`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/clients/BadUrlClient.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/clients/LogisticsFeignClient.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/config/ResilienceConfiguration.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/config/ResilienceProperties.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/controllers/ClientController.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/controllers/ClientErrors.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/controllers/DemoController.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/services/LogisticsResilientService.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/services/ResilientCalls.java`
- `microservices/logistics-client/src/main/resources/application.yml`
- `microservices/logistics-client/src/test/java/tn/fst/logisticsclient/FeignHttpTest.java`
- `microservices/logistics-client/src/test/java/tn/fst/logisticsclient/LogisticsClientApplicationTests.java`
- `microservices/logistics-client/src/test/java/tn/fst/logisticsclient/config/ResilientCallsTest.java`
- `microservices/logistics-service/pom.xml`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/controllers/FaultController.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/controllers/LogisticsErrors.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/entities/Logistics.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/services/LogisticsServiceImpl.java`
- `microservices/logistics-service/src/main/resources/application.yml`
- `microservices/logistics-service/src/test/java/tn/fst/logistics/DatabaseFailureHttpTest.java`
- `microservices/logistics-service/src/test/java/tn/fst/logistics/LogisticsHttpTest.java`
- `microservices/logistics-service/src/test/java/tn/fst/logistics/LogisticsServiceApplicationTests.java`
- `microservices/scripts/Verify-Logistics.ps1`
