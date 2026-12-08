# Observability, tracing and controlled failure demonstrations

## Scope and environment

This milestone preserves Java 17, Spring Boot 4.0.9, Spring Cloud 2025.1.4, Axon Framework 4.13.0 and Axon Server 2025.2.1. It adds telemetry to the nine existing Spring applications without changing business APIs, the monolith, frontend or unrelated deployment infrastructure. Previous milestone tip: `1e93466`. No push is performed.

Preflight on 2026-12-08 found approximately 14 GB free RAM out of 32 GB, the existing MySQL80 service running, and unrelated WSL listeners on 8080/8081. The demonstration instead uses configurable Gateway/Logistics ports 18080/18081/18082. Docker Desktop reports running, but its Linux engine API returns **HTTP 500** for version, info and container inventory. No Docker reset, prune, volume deletion or unrelated process termination is attempted.

Docker runtime checks are therefore separate from native verification. The native mode runs real Prometheus, Grafana and Zipkin processes, not mocks, and verifies real Java/MySQL traffic. It does **not** prove Docker container readiness or a new Docker Axon regression run. Blocked checks are recorded explicitly in each native run's limitations.json.

## Architecture

```mermaid
flowchart LR
    User --> Gateway[Gateway]
    Gateway --> Events[Events]
    Gateway --> Feedback[Feedback]
    Gateway --> Statistics[Statistics]
    Gateway --> Consumer[Logistics consumer]
    Events --> Participants[Participants]
    Events --> Logistics[Logistics instances A and B]
    Feedback --> Events
    Feedback --> Participants
    Statistics --> Events
    Statistics --> Participants
    Statistics --> Logistics
    Statistics --> Feedback
    Consumer --> Logistics
    Apps[Nine Spring applications and replica] -->|Actuator metrics scraped| Prometheus
    Grafana -->|PromQL datasource| Prometheus
    Apps -->|Brave spans over HTTP| Zipkin
    Events --> Axon[Existing Axon Server]
    Events --> CQRS[Connection and projection metrics]
    CQRS --> Prometheus
```

The asynchronous Axon tracking processor is a separate execution boundary. This milestone exposes connection/running/error gauges and projector handler counters. It does not claim that Axon gRPC commands or asynchronously replayed events retain the originating HTTP trace. Dedicated Axon tracing propagation is not implemented or verified.

## Versions and compatibility

| Component | Selected version / dependency |
|---|---|
| Application runtime | Existing Java 17 / Boot 4.0.9 / Cloud 2025.1.4 |
| Tracing | Boot-managed spring-boot-starter-zipkin: Brave + Micrometer Tracing |
| Feign observations | Cloud-managed io.github.openfeign:feign-micrometer |
| Prometheus | prom/prometheus:v3.5.0; matching Windows binary |
| Grafana | grafana/grafana:12.3.0; matching OSS Windows binary |
| Zipkin | openzipkin/zipkin:3.5.1; matching Java 17 executable JAR |

Compatibility was checked against [Boot 4 tracing documentation](https://docs.spring.io/spring-boot/4.0/reference/actuator/tracing.html), [OpenFeign observation support](https://docs.spring.io/spring-cloud-openfeign/reference/spring-cloud-openfeign.html), [Zipkin Java/Docker instructions](https://zipkin.io/pages/quickstart.html) and [Grafana's official Windows release](https://grafana.com/grafana/download/12.3.0?edition=oss&platform=windows). There are no Sleuth dependencies or framework downgrades. Public image manifests were fetched independently of the unavailable Docker daemon; pinned image existence and Zipkin's native docker-healthcheck command were confirmed. That metadata check is not container execution.

## Application metrics and tracing

All nine applications expose only health, info and prometheus management endpoints. Config Server, Eureka and Gateway were missing Prometheus registry support; it is now present. Config/Eureka have local telemetry configuration because they bootstrap the rest of the applications. Other applications receive shared configuration from Config Server.

Metric common tags are application and instance (`application:port`). Prometheus targets carry matching labels and honor application-provided labels, avoiding exported_instance/exported_application duplicates. HTTP route templates, named dependencies, bounded outcomes and circuit transitions are used as labels. Event IDs, participant IDs, resource IDs and trace IDs are not metric labels.

HTTP server histogram buckets are enabled for average and percentile latency queries. JVM memory and CPU meters come from the existing Actuator/Micrometer instrumentation. Target up is **scrape availability**, not database readiness: a process may expose metrics while its database is down. Correlate availability with HTTP errors and resilience panels.

| Metric | Meaning |
|---|---|
| http_server_requests_seconds_count / sum / bucket | HTTP counts, durations and latency histogram |
| jvm_memory_used_bytes | JVM memory by area/pool |
| process_cpu_usage | CPU usage fraction |
| resilience4j_circuitbreaker_state | State indicators, labelled by state |
| resilience4j_retry_calls_total | Logical retry outcomes, labelled by kind |
| resilience4j_ratelimiter_available_permissions | Current local limiter permissions |
| resilience_logical_permits_total | Granted/rejected logical permissions |
| resilience_physical_attempts_total | Physical protected dependency attempts, including retries |
| resilience_circuit_transitions_total | State transitions; captures brief HALF_OPEN states between scrapes |
| events_axon_connected | Actual Axon client connection state |
| events_projection_running / events_projection_error | Tracking processor operational flags |
| events_projection_handled_total | Handler applied/duplicate counters by event kind, not an atomic transaction ledger |

Existing TaggedResilience4j binders are reused once per registry. New counters attach to existing and newly created named entries. They do not replace or double-bind the existing meters. Gateway routing observations use gateway.downstream.requests, and Feign observations use feign.client.requests: their label conventions differ from Boot RestClient's http.client.requests. Distinct names prevent Prometheus rejecting same-named meters with incompatible tag keys, while preserving the tracing observations.

Sampling defaults to 100% for the reproducible local demonstration, configurable through TRACING_SAMPLING_PROBABILITY. W3C trace context is configured, with automatic Reactor context propagation for Gateway. ZIPKIN_ENDPOINT defaults to http://localhost:19411/api/v2/spans; Boot 4 uses management.tracing.export.zipkin.endpoint. Boot's default log correlation includes trace/span IDs. Exporting telemetry is asynchronous; an unavailable collector is not a fabricated business success or a reason to retry a business write.

## Prometheus and Grafana

The committed file_sd target list covers nine applications plus a real second Logistics instance. Docker uses host.docker.internal to reach Windows-hosted Java processes. The verifier renders a run-local list using its configured ports; native mode uses 127.0.0.1. Scrape and evaluation intervals are five seconds. Additional replicas can be added as extra file_sd entries with unique application:port instance labels; no application entity changes are needed.

Grafana automatically provisions the events-prometheus datasource and events-distributed dashboard in the default folder. It has service/instance selectors, a five-second refresh, readable legends, appropriate duration/byte/CPU/request units, and sixteen panels:

- Available instances and per-instance scrape availability.
- Throughput, average latency, p95 latency and server error rates.
- JVM heap memory and process CPU.
- Circuit states and transition counters.
- Retry outcomes and physical attempts.
- Logical limiter permissions/rejections and remaining permissions.
- Actual requests served by each instance.
- Axon connectivity and tracking processor health.

Empty data is not silently replaced with healthy zero values. CQRS health is available only with the cqrs profile; projection handler counts appear after real event delivery. The native demonstration intentionally points Axon at an unavailable endpoint to demonstrate actual disconnected gauges while existing legacy business flows continue; it does not pretend to process new Axon commands.

Example PromQL, also validated by the verifier against real data:

```promql
count(up{job="spring"} == 1)
sum by(application) (rate(http_server_requests_seconds_count[1m]))
histogram_quantile(0.95, sum by(le,application) (rate(http_server_requests_seconds_bucket[1m])))
sum by(application,instance) (http_server_requests_seconds_count)
resilience_logical_permits_total{result="rejected"}
resilience_circuit_transitions_total{transition="OPEN_TO_HALF_OPEN"}
```

## Startup and shutdown

| Surface | Default demonstration URL |
|---|---|
| Gateway | http://localhost:18080 |
| Logistics replicas | http://localhost:18081 and :18082 |
| Consumer / Events / Participants / Feedback / Statistics | :8083 / :8084 / :8085 / :8086 / :8087 |
| Config / Eureka | :8888 / :8761 |
| Prometheus | http://localhost:19090 |
| Grafana | http://localhost:13000 |
| Zipkin | http://localhost:19411/zipkin/ |
| Existing Axon dashboard / gRPC | :8024 / :8124 |

Build all nine modules before starting JARs. Use the previous milestone's restricted database setup and individual application startup commands, adding `--server.port=18080` for Gateway and `--server.port=18081` for Logistics; start a second Logistics process on 18082 with the same database and Eureka application name. Fault demonstrations require demo on the consumer and both Logistics processes. Normal operation must omit demo.

```powershell
$modules='config-server','eureka-server','api-gateway','logistics-service','logistics-client','participant-service','events-service','feedback-service','statistics-service'
foreach($module in $modules){
  .\mvnw.cmd -B -f "microservices/$module/pom.xml" verify
  if($LASTEXITCODE -ne 0){throw "Failed: $module"}
}
$env:ZIPKIN_ENDPOINT='http://localhost:19411/api/v2/spans'
$env:GRAFANA_ADMIN_PASSWORD=[System.Net.NetworkCredential]::new('',(Read-Host 'Grafana admin password' -AsSecureString)).Password
docker compose -p events-observability -f microservices/infrastructure/observability/compose.yml config --quiet
docker compose -p events-observability -f microservices/infrastructure/observability/compose.yml up -d --wait --wait-timeout 120
```

Grafana admin username defaults to demo-admin; no password is committed. PROMETHEUS_PORT, GRAFANA_PORT and ZIPKIN_PORT configure host ports. Set ZIPKIN_ENDPOINT to match a changed Zipkin port. PROMETHEUS_TARGETS_FILE optionally points to a rendered target JSON file. Docker ports are loopback-bound. Persistent named volumes retain Prometheus (seven-day retention) and Grafana state. Zipkin intentionally uses bounded in-memory demonstration storage; traces are lost on collector restart. No durable trace-history claim is made.

The Axon stack remains separate and unchanged:

```powershell
docker compose -p events-axon -f microservices/infrastructure/axon/compose.yml up -d --wait --wait-timeout 120
# Stop only the selected observability project, retaining its volumes:
docker compose -p events-observability -f microservices/infrastructure/observability/compose.yml stop
```

When Docker is unavailable, explicitly select native verification:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Install-ObservabilityTools.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-Observability.ps1 -Native
# Docker mode, once the daemon is healthy:
powershell -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-Observability.ps1
```

The installer downloads pinned official native artifacts into ignored target/observability-tools and validates SHA-256 checksums. It does not install Windows services or change system settings. The verifier accepts GatewayPort, LogisticsPort, ReplicaPort, PrometheusPort, GrafanaPort, ZipkinPort, DatabasePort, ToolsDirectory and MySqlServer parameters. It generates a fresh Grafana password in memory, initializes an isolated native MySQL on 13311 with restricted accounts, starts only owned processes, retains local evidence, restores its environment and stops only its own resources. Existing MySQL80 and unrelated WSL listeners remain untouched.

## Five failures and load balancing

Existing demo-only fault endpoints are preserved. They are absent without demo; the verifier does not add normal-operation fault controls.

| Scenario | Introduction / detection | Actual policy and expected response | Recovery |
|---|---|---|---|
| Service unavailable | Stop only owned Logistics instances; Feign connection/discovery errors | Three transient attempts, then 503; five failing logical calls can open the breaker; OPEN short-circuits without physical attempts | Restart owned instances, wait for discovery and OPEN interval; three HALF_OPEN successes close the breaker |
| Response >5 seconds | GET /client/faults/slow calls existing delayed demo provider | Five-second read timeout per attempt, three attempts with two 500 ms delays; approximately 16 seconds then 504 | Normal resource calls succeed after slow requests cease |
| Incorrect response | GET /client/faults/corrupted returns invalid resource data | Validation rejects with 502, one physical attempt; no retry for malformed data | A valid resource request succeeds |
| Network/misconfigured URL | GET /client/faults/bad-url uses the existing unavailable address | Three total physical attempts, at least 1000 ms in retry delays, then 503 | Normal discovered client remains usable |
| External dependency | Stop only the verifier's isolated MySQL, never MySQL80 | Provider returns DATABASE_UNAVAILABLE 503; consumer retries three times then explicit fallback 503 | Restart isolated MySQL and verify data/statistics persistence and breaker recovery |

Rate limiting is five logical permissions per fixed one-second period per instance, outside the breaker/retry decorators. Physical retries do not acquire extra permits. A burst records 429 responses and rejected-permission counters. Circuit transition counters preserve evidence of HALF_OPEN even when it is shorter than the scrape interval. The verifier records actual timings, attempt deltas, status codes, metrics and trace IDs; it does not infer all scenarios solely from configuration.

Load balancing starts two real Logistics processes with different ports and the same Eureka name. Feign /client/instance responses identify actual serving ports. After stopping one owned instance, the verifier waits for discovery propagation and checks requests all reach the survivor, plus Prometheus up=0 for the stopped target. Restarting it must restore request distribution and both scrape targets. Dashboard instance traffic comes from actual HTTP counters, not fake alternation.

## Executed results and limitations

The final native runtime completed with exit code 0: **64 assertions passed, zero failures**. Evidence: [results.json](../target/observability-runtime-20261208-231439/results.json), plus prometheus-targets.json, grafana-dashboard.json, trace-index.json, individual trace JSON files and process logs in the same ignored directory. This run contained zero metric-registration-failed warnings.

Statistics trace `e95aacdd6f25426a85aa429aca807560` includes api-gateway, statistics-service, events-service, participant-service, logistics-service and feedback-service. Actual client/server parent relationships were checked. Zipkin exporters flush asynchronously, so the verifier polls until every expected service has exported rather than accepting the first partial trace response.

| Executed check | Result |
|---|---|
| Ten actual Prometheus targets, including real replica | PASS |
| Provisioned Grafana datasource health and dashboard API | PASS |
| All 16 panel PromQL queries return live series | PASS |
| Grafana backend executes datasource query | PASS |
| Statistics trace joins Gateway and all five business services | PASS |
| Events/Participant, Events/Logistics and Feedback Feign traces | PASS |
| Two-instance distribution, survivor failover, restart redistribution | PASS |
| All five controlled failure types, responses and recovery | PASS |
| Retry attempt/timing checks, limiter rejections, OPEN and HALF_OPEN metrics | PASS |
| Isolated MySQL restart and business statistics recovery | PASS |
| Existing MySQL80 remains running | PASS |
| Docker container readiness / new Docker Axon runtime regression | BLOCKED: daemon HTTP 500 |
| Visual dashboard browser review | Not performed; provisioning/API/query checks executed |

All nine microservice Maven verify suites passed, **71 tests**, zero failures/errors/skips. The unchanged monolith's H2-only test suite also passed **170 tests**, making **241 Maven tests total**. Evidence: target/*-observability-verify.log and target/monolith-observability-regression.log. Added tests cover logical permits versus physical retries, registry transition instrumentation, and duplicate-safe projection counters with bounded labels. The CQRS-profile tests include unavailable-Axon behavior; these do not substitute for the blocked real Docker Axon restart regression.

The three existing runtime regression suites use the unchanged port-adapted copies described in [CQRS verification](MICROSERVICES-CQRS-AXON.md), retaining all original business assertions.

| Regression | Assertions | Evidence |
|---|---:|---|
| Logistics | 21 passed | [results.json](../target/logistics-runtime-20261208-232004/results.json) |
| Events/Participants | 42 passed | [results.json](../target/events-participants-runtime-20261208-232313/results.json) |
| Full business architecture | 53 passed | [results.json](../target/business-runtime-20261208-232552/results.json) |

All four final runtime commands exited 0: **180 assertions passed, zero failures** (64 observability + 21 Logistics + 42 Events/Participants + 53 business). Earlier failed development runs are excluded from this successful total. Final cleanup found zero listeners on verification application, telemetry and isolated MySQL ports; MySQL80 remained running. No protected monolith/frontend/root-build/cloud files, existing Axon Compose configuration or existing verification scripts changed. No browser visual review was performed.

Docker container readiness and a new Docker Axon end-to-end regression remain blocked by the exact daemon HTTP 500 described above; they are not silently counted as passed native checks. The existing CQRS verifier and Axon Compose files remain unchanged. Final Docker preflight evidence is target/observability-docker-final-preflight.log; Compose syntax validation exited 0 without requiring a working daemon.

Corrected development issues:

- First native run could not create Grafana's SQLite file because its run-local data directory was absent. The verifier now creates data/log directories before startup.
- A PromQL vector containing one result was unwrapped to a PowerShell object, causing a false ten-target failure. Retained Prometheus history independently showed all ten targets up. Query results now retain array shape.
- Gateway and Boot HTTP clients originally reused a metric name with incompatible tag keys. Routing and Feign observations now use distinct names, preserving tracing.
- Grafana 12.3.0's native Windows SQLite nested-folder path failed on a localized timestamp format. Default-folder provisioning succeeded in an isolated smoke check; no system timezone or existing data was changed.
- Runtime observability-runtime-20261208-231051 initially inspected a partial Zipkin trace before all JVM exporters flushed. The collector now polls for expected services and allows remaining parent spans to arrive. The final run verified all six service names and span relationships.

Remaining limits: local unauthenticated business APIs, per-instance quotas, unpaged application datasets, single-node telemetry backends, in-memory Zipkin traces, configurable full sampling for demonstration, no complete asynchronous Axon trace propagation, and the unresolved external Docker daemon failure. The dashboard is provisioned as code and validated through APIs/PromQL; visual browser review is reported separately if performed. No frontend migration, cloud deployment or unrelated CI changes are included.
