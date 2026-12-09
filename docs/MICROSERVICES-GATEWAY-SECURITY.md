# Minimal Gateway security and OpenAPI

## Design

The existing reactive Spring Cloud Gateway had no authentication. This milestone adds Spring Security's Boot-managed WebFlux support and one `OPERATOR` account. It does not add JWT, OAuth2, Keycloak, registration or an identity microservice.

- HTTP Basic authenticates each Gateway request. The security context and request cache are not stored in a server session.
- There are **no default production credentials**. Missing username/hash configuration fails startup.
- The server accepts a salted PBKDF2-HMAC-SHA256 hash, 310,000 iterations, with Spring's `{pbkdf2@SpringSecurity_v5_8}` identifier. Plaintext is not stored in application configuration or Git.
- `GATEWAY_USERNAME` and `GATEWAY_PASSWORD_HASH` are the server inputs. The launcher can read the existing ignored Windows DPAPI bundle; it passes only the username/hash to Gateway.
- CSRF remains enabled using Spring Security's HttpOnly cookie repository and default masked token handler. An authenticated `GET /auth/session` returns the masked token and header name. Writes require the cookie plus `X-XSRF-TOKEN`.
- Angular sends Basic and CSRF only to the configured Gateway API origin/path. Credentials/token remain in memory, never localStorage/sessionStorage, URLs or logs. Reload signs out. A rejected request clears the workspace without retrying a write.
- Gateway removes incoming Authorization, Cookie and X-XSRF-TOKEN before proxying downstream. Feign communication is unchanged.
- CORS access from other origins is not enabled. The frontend continues to use the same-origin Angular proxy.

The selected springdoc **3.0.0** matches the version already used by Logistics, Feedback, Statistics and the consumer. It now also documents Events and Participants. Springdoc's [compatibility documentation](https://springdoc.org/index.html) identifies 3.x as the Spring Boot 4 line. The CSRF approach follows the [reactive Spring Security reference](https://docs.spring.io/spring-security/reference/reactive/exploits/csrf.html).

## Access matrix

| Gateway resource | Access |
|---|---|
| GET `/actuator/health`, `/actuator/health/**` | Public local readiness/liveness |
| GET `/actuator/prometheus` | Public local monitoring |
| Business CRUD, registrations, assignments, reservations, Feedback, Statistics | OPERATOR; unsafe methods also require CSRF |
| CQRS commands, queries, history, status | OPERATOR; commands also require CSRF |
| `/instance`, `/client/**` | OPERATOR, preserving balancing/resilience demonstrations |
| `/swagger-ui/**`, `/openapi/**`, Swagger configuration | OPERATOR |
| Unknown paths/other management endpoints | Authenticated OPERATOR; routing/exposure still applies |

Unauthenticated/invalid business **reads** return 401. Invalid writes can return 403 at the CSRF filter before authentication is considered. Valid Basic without a valid CSRF token returns 403 for unsafe methods. This is a one-role academic application; no fictional multi-user RBAC or JWT expiration/audience tests are claimed.

The API login endpoint returns JSON 401 instead of triggering a native browser Basic dialog. Documentation endpoints include a Basic challenge so a browser can open Swagger directly. The native documentation login is separate from Angular's memory-only login; closing that documentation browser context clears the verification context. Angular Sign out cannot revoke a browser's separately cached native Basic credentials.

## Local network boundary

Gateway and all extracted services default to `SERVICE_BIND_ADDRESS=127.0.0.1` through shared configuration. Config and Eureka also bind loopback by default. Docker telemetry/Axon ports already bind loopback in Compose. The Angular launcher binds loopback.

Business services remain unauthenticated **inside this trusted local boundary**, so existing Feign calls and discovery do not need user credentials. A local process/user can call those ports directly. Gateway authentication is not a host firewall or service-to-service zero-trust security. Do not expose these service ports or unprotected infrastructure externally. If deployment changes the bind address, enforce private network/firewall rules or service authentication before claiming a protected external boundary.

Config Server, Eureka, Axon, Prometheus, Zipkin and direct Swagger are local infrastructure, not protected by Gateway. Grafana keeps its existing authentication. No infrastructure passwords, schemas, volumes or data were reset.

**HTTPS is mandatory outside loopback development.** Basic uses Base64, not encryption. Terminate HTTPS correctly, secure forwarded-header handling/cookies and keep the internal network private. One shared operator account provides no individual audit identity, registration, password recovery, revocation API, MFA or distributed login throttling. The slow salted hash does not replace login rate limiting. Those are limitations, not additional implemented features.

## Credential setup and use

Choose your own dedicated account privately, or generate a random verification account:

```powershell
# Secure interactive prompt. Refuses an existing credential file.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-GatewayCredentials.ps1
# Alternative: random username and 32-byte random password, never printed.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-GatewayCredentials.ps1 -Generate
```

The bundle `.application/gateway-credentials.clixml` is protected with Windows DPAPI for the same user/machine and ignored by Git. Do not delete/recreate it as an implicit rotation while the Gateway is running. A reviewed rotation requires a new encoded server configuration and approved Gateway restart.

For the generated account, a human can open a local masked credential viewer:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/View-GatewayCredentials.ps1
```

The viewer does not write console output or clipboard contents. Password reveal is an explicit human action; avoid recording that dialog. Enter the credentials at `http://127.0.0.1:4200`. Do not use a database account or paste passwords into chat.

Normal official launcher Start reads the Gateway bundle and still requires the original database/Grafana credentials. No credentials are written into launcher state or telemetry targets. Startup/history checks now authenticate. The existing isolated fault scripts generate ephemeral random Gateway test credentials and obtain CSRF tokens for their writes; their fault assertions remain intact. The concurrent Feedback verifier prepares both requests before dispatching them together.

## API client contract

GETs need Basic. To write, use the same HTTP client's cookie jar:

1. Authenticate `GET /auth/session`.
2. Retain the response cookie and `csrfToken` from the JSON response.
3. Send Basic plus `X-XSRF-TOKEN: <masked token>` with the write.
4. Do not blindly retry command/POST failures or uncertain timeouts.

The helper `GatewayAuthentication.ps1` supports the existing PowerShell verifiers, demo initializer and persistence checks without printing credentials. `Initialize-DemoData.ps1 -PlanOnly` remains non-writing.

## Swagger URLs

| API | Direct local Swagger UI | Authenticated Gateway schema |
|---|---|---|
| Events (CRUD, registrations, assignments, CQRS) | http://127.0.0.1:8084/swagger-ui/index.html | http://127.0.0.1:18080/openapi/events |
| Participants | http://127.0.0.1:8085/swagger-ui/index.html | http://127.0.0.1:18080/openapi/participants |
| Logistics (including reservation/cost) | http://127.0.0.1:18081/swagger-ui/index.html | http://127.0.0.1:18080/openapi/logistics |
| Feedback | http://127.0.0.1:8086/swagger-ui/index.html | http://127.0.0.1:18080/openapi/feedback |
| Statistics | http://127.0.0.1:8087/swagger-ui/index.html | http://127.0.0.1:18080/openapi/statistics |
| Logistics consumer | http://127.0.0.1:8083/swagger-ui/index.html | http://127.0.0.1:18080/openapi/consumer |

**Central UI:** http://127.0.0.1:18080/swagger-ui/index.html

The central UI reuses existing Logistics Swagger assets, adds no Gateway springdoc dependency, and offers all six schemas. It is intentionally **read-only** (`supportedSubmitMethods: []`), so Swagger cannot bypass the application's CQRS/CSRF workflow. Direct local Swagger can execute the direct service contract and therefore must stay inside the trusted local boundary. Read-only central documentation is not a promise of authenticated direct service access.

OpenAPI includes inferred request/response DTOs and validation constraints, explicit error responses, integer Feedback ratings, CQRS accepted/pending query responses and typed created/updated history payloads. Legacy Event CRUD is retained for compatibility; the application sends new metadata through CQRS. No CQRS DELETE operation is introduced.

## Reproducible verification

Run against the full, already-running stack with the DPAPI credential available:

```powershell
# Real browser/API security and business workflows. Creates identifiable records.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-GatewaySecurity.ps1

npm.cmd --prefix frontend test
npm.cmd --prefix frontend run build

# Existing isolated storage guards; no application lifecycle action.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ApplicationStorage.ps1
```

The browser runner uses an existing Playwright installation (`PLAYWRIGHT_MODULE`, installed package, or the previously available ignored `target/application-browser/node_modules/playwright`) and Edge. It never mocks responses or restarts services. It records created IDs, cleans up its own Feedback/registrations/associations and archives its own Participants/resources. Its identifiable CQRS Event remains because deletion is unsupported. Do not run simultaneous mutation/fault verifiers on the demonstration stack.

## Actual execution evidence

Verified on 9 December 2026 against the actual application after the approved official-launcher Stop/build/Start cycle. All four existing database credentials were validated before stopping. A wrapper interruption during Start was recovered by resuming startup with the same pinned containers; no second Stop, volume replacement or data reset occurred.

- Nine Maven modules: **82 tests passed**, zero failures/errors; packaged successfully. Gateway security/routing, Events/Participants OpenAPI, CQRS/projection and downstream regressions included. These are isolated tests, separate from live evidence.
- Angular: **51 tests passed**; production build passed (**465.97 kB** initial bundle).
- Real Edge/Playwright + HTTP: **40 acceptance checks passed**. Unauthorized and invalid authentication, CSRF rejection, login/sign-out, all six OpenAPI contracts and central Swagger, CQRS create/update/history, Participant registration, reserved resource assignment, cost **41.25**, Feedback rating/count, duplicate rejection, dashboard agreement, two-instance balancing, rate limiting and recovery all passed.
- All **10 Prometheus targets UP** at `http://127.0.0.1:19090`; all ten Java listeners verified `127.0.0.1`; Java health endpoints UP. Persistent storage validation passed. **24 storage guard assertions** passed.
- All pre-existing Event histories remained identical during live tests. Test Feedback and associations were deleted; test Participant/resource archived through supported APIs. CQRS test Events **5 and 6** remain identifiable because deletion is unsupported.

Sanitized check-by-check evidence: [gateway-security-20261209.json](evidence/gateway-security-20261209.json). Local screenshots and full manifest are in ignored `.application/security-verification-complete/`.

Two runner issues (ambiguous Swagger locator and Angular bootstrap/login timing) were corrected before the successful full run. An initial package attempt encountered a Windows JAR lock; the approved maintenance cycle resolved it.

No deliberate service shutdown or full five-fault live matrix was repeated during this milestone. Existing verifier scripts were adapted for authentication/CSRF but their entire fault suites were not rerun on the demonstration stack. Basic authentication has no production TLS, account lifecycle, brute-force protection or per-user auditing. Direct local service access is a documented trust boundary, not end-to-end authentication. Legacy isolated verification helpers recognize Gateway ports 8080/18080; adapting their port selection is required for other verifier Gateway ports.

## Milestone file inventory

The commit includes only this milestone; pre-existing frontend redesign changes remain in the working tree.

- `docs/MICROSERVICES-APPLICATION-GUIDE.md`
- `docs/MICROSERVICES-GATEWAY-SECURITY.md`
- `docs/evidence/gateway-security-20261209.json`
- `frontend/e2e/verify-gateway-security.cjs`
- `frontend/src/app/app.config.ts`
- `frontend/src/app/app.html`
- `frontend/src/app/app.spec.ts`
- `frontend/src/app/app.ts`
- `frontend/src/app/core/gateway-auth.service.spec.ts`
- `frontend/src/app/core/gateway-auth.service.ts`
- `frontend/src/app/core/gateway-login.component.ts`
- `microservices/api-gateway/pom.xml`
- `microservices/api-gateway/src/main/java/tn/fst/gateway/GatewayDocumentationController.java`
- `microservices/api-gateway/src/main/java/tn/fst/gateway/GatewaySecurity.java`
- `microservices/api-gateway/src/main/java/tn/fst/gateway/GatewaySessionController.java`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/ApiGatewayApplicationTests.java`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/GatewayRoutingTest.java`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/GatewaySecurityFixture.java`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/GatewaySecurityTest.java`
- `microservices/config-repo/api-gateway.yml`
- `microservices/config-repo/application.yml`
- `microservices/config-server/src/main/resources/application.yml`
- `microservices/eureka-server/src/main/resources/application.yml`
- `microservices/events-service/pom.xml`
- `microservices/events-service/src/main/java/tn/fst/events/config/OpenApiConfiguration.java`
- `microservices/events-service/src/main/java/tn/fst/events/cqrs/CqrsController.java`
- `microservices/events-service/src/test/java/tn/fst/events/cqrs/CqrsUnavailableHttpTest.java`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/config/OpenApiConfiguration.java`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/config/OpenApiConfiguration.java`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/config/OpenApiConfiguration.java`
- `microservices/participant-service/pom.xml`
- `microservices/participant-service/src/main/java/tn/fst/participants/config/OpenApiConfiguration.java`
- `microservices/participant-service/src/test/java/tn/fst/participants/ParticipantHttpTest.java`
- `microservices/scripts/ApplicationStorage.ps1`
- `microservices/scripts/GatewayAuthentication.ps1`
- `microservices/scripts/Initialize-ApplicationStorage.ps1`
- `microservices/scripts/Initialize-DemoData.ps1`
- `microservices/scripts/Initialize-GatewayCredentials.ps1`
- `microservices/scripts/Start-Application.ps1`
- `microservices/scripts/Verify-Application.ps1`
- `microservices/scripts/Verify-ApplicationPersistence.ps1`
- `microservices/scripts/Verify-BusinessArchitecture.ps1`
- `microservices/scripts/Verify-CQRS.ps1`
- `microservices/scripts/Verify-EventsParticipants.ps1`
- `microservices/scripts/Verify-GatewaySecurity.ps1`
- `microservices/scripts/Verify-Logistics.ps1`
- `microservices/scripts/Verify-Observability.ps1`
- `microservices/scripts/View-GatewayCredentials.ps1`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/config/OpenApiConfiguration.java`
