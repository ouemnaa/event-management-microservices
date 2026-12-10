# SonarQube and JaCoCo for the distributed application

## Audit and scope

The root `pom.xml` already had JaCoCo 0.8.15, but only for the original monolith. The root `Jenkinsfile` runs that POM and publishes `target/site/jacoco`; its branch-derived Sonar projects therefore do not establish microservices coverage. The Ansible Sonar/Jenkins configuration under `platform/` belongs to the earlier remote DevOps stack. None of these legacy pipelines, projects, databases or volumes was modified for this milestone.

The nine independent Spring Boot POMs previously had no coverage agent. `microservices/pom.xml` now provides an opt-in reactor; each service retains its existing Spring Boot parent, Java 17, Spring Boot 4.0.9, Spring Cloud 2025.1.4 and Axon 4.13.0 versions. `frontend/pom.quality.xml` is analysis metadata for the existing Angular app, not a competing frontend. `microservices/coverage-report/pom.xml` aggregates all nine service reports using their real execution data.

The dedicated Sonar project analyzes the nine services' Java sources/tests, configuration and infrastructure under `microservices/config-repo` and `microservices/infrastructure`, plus `frontend/src`. There is no shared Java application module outside those services. PowerShell automation is not covered by JaCoCo and is not claimed as analyzed Java. The original monolith, legacy secondary frontends, AWS/platform directories, dependencies, generated bundles and build output are outside this project. Business classes, repositories, DTOs, configuration classes and difficult branches are not excluded from Java coverage.

## Existing and dedicated Sonar storage

A stopped container named `sonarqube` was found with existing anonymous volumes mounted at `/opt/sonarqube/{data,extensions,logs,temp}`. It remains untouched and stopped; its data was not opened, migrated or reset. No existing Sonar project was changed.

The new Compose project is **`events-microservices-quality`**, using only new `quality-data`, `quality-extensions` and `quality-logs` volumes. The image is pinned by digest to the locally inspected **SonarQube Community Build 26.9.0.129388**. It listens only at **127.0.0.1:19000**, separate from the application launcher and recovery monitor. Its embedded database is appropriate for an academic evaluation, not production upgrades or scaling; production deployment requires an independently planned supported external database. Elasticsearch bootstrap checks are disabled for this local demonstration container only. No host sysctl, existing container or unrelated Docker infrastructure was modified.

Project dashboard: [Event Management Microservices](http://127.0.0.1:19000/dashboard?id=event-management-microservices).

## Compatibility and credentials

JaCoCo 0.8.15 supports the project's Java 17 bytecode. Maven remains 3.8.6. SonarScanner for Maven 5.2.0.4988 provisions its own newer JRE, while compilation/tests continue on Java 17. Scanner runtime and target Java version are separate concepts; see [Sonar scanner requirements](https://docs.sonarsource.com/sonarqube-server/analyzing-source-code/scanners/scanner-environment/general-requirements). The scanner also provisions its JavaScript runtime. A JavaScript memory bound and explicit primary-frontend tsconfig paths avoid discovering unrelated legacy/tooling tsconfigs.

The existing application JARs must remain unchanged while recovery is active. The `quality` Maven profile redirects all service output to `target/quality`. Commands run through `test`, not `package`, `install`, or a root `clean`. These builds cannot replace the running JARs or invalidate the supervisor's pinned artifact hashes. Individual reports are also produced during a normal module `test`; the aggregate's isolated data path is intentionally designed for `-Pquality`.

The dedicated server's initial default password was immediately replaced with a randomly generated password. A project-scoped analysis token and the local operator password are stored only as Windows-DPAPI SecureStrings in ignored `.application/quality-credentials.clixml`. Tokens are passed via `SONAR_TOKEN`, never command-line arguments or Git. Hotspot evidence uses the encrypted operator account for a read-only request because a project analysis token cannot review hotspots. On CI, supply an appropriately authorized Jenkins secret-text credential.

For local human sign-in, run this masked viewer; it does not print values or copy to the clipboard:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/View-QualityCredentials.ps1
```

## Reproducible execution

Prerequisites: existing Java 17/Maven wrapper, Node/npm, Python 3, frontend dependencies installed using the lockfile, Docker, and access to the already pinned Sonar image. Do not run several quality builds against the same output directories concurrently.

```powershell
# Dedicated quality server only. No effect on the application or old Sonar container.
docker compose -p events-microservices-quality -f microservices/infrastructure/quality/compose.yml up -d
Invoke-RestMethod http://127.0.0.1:19000/api/system/status

# First creation only, after status UP. Refuses existing encrypted credentials.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-QualityServer.ps1

# Fresh tests, actual reports and counter validation; no running JAR replacement.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Invoke-QualityTests.ps1 -Label demonstration

# Scan, wait for compute task, collect findings and fail nonzero for a failed gate.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Invoke-QualityAnalysis.ps1 -Label demonstration

# Optional actual browser screenshot. Uses the already available Playwright/Edge.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Capture-QualityDashboard.ps1
```

The scripts retain Maven/Angular output under `target/quality-tests-<label>` and actual Sonar responses/task IDs under `target/quality-analysis-<label>`. Labels distinguish evidence runs. `Invoke-QualityAnalysis.ps1 -CollectOnly` retrieves evidence from an existing completed task without rescanning. A failed Quality Gate is reported as an error after evidence is saved; no rules, thresholds or issue resolutions are changed automatically.

Low-level Maven command:

```powershell
.\mvnw.cmd -B -f microservices/pom.xml -Pquality test
python microservices/scripts/Summarize-QualityCoverage.py
```

Coverage report locations:

- Per-service HTML/XML/CSV: `microservices/<service>/target/quality/site/jacoco/`.
- Actual aggregate HTML/XML/CSV: `microservices/coverage-report/target/site/jacoco-aggregate/`.
- Raw Angular LCOV and coverage summary: `frontend/coverage/`.
- Source-mapped Angular LCOV: `frontend/coverage/sonar-lcov.info`.
- Actual Angular execution report: `frontend/coverage/sonar-tests.xml`.

The aggregate is weighted by covered/missed counters, not an average of percentages. The summary script rejects aggregates that do not match the sum of all module counters and rejects failed tests. Infrastructure bootstrap classes remain in the denominator; their uncovered `main` methods produce low percentages and are not hidden.

Angular 20's Vitest builder emits source paths beneath a temporary `dist/test-out` prefix. `Normalize-FrontendCoverage.py` maps them back to existing `src` files, preserves all line/branch counters, retains the raw report, and lists generated bundle-only records in `source-mapping.json`. `Convert-FrontendTestReport.py` maps actual Vitest JSON cases back to `.spec.ts` sources, validates the exact test count and produces Sonar's generic execution XML. No browser end-to-end execution is misrepresented as unit coverage.

`microservices/Jenkinsfile.quality` is a separate opt-in Windows-agent job. It publishes Surefire results, coverage and Sonar evidence and uses `microservices-sonar-token` from Jenkins credentials. It has **not** been executed on Jenkins; the existing stopped Jenkins container was not started. Configure the agent/tools/dependencies and credential before using it. The root monolith Jenkinsfile remains unchanged.

## Analysis findings and improvements

Initial actual analysis: 7 bugs, 0 vulnerabilities, 0 security hotspots, 217 code smells, 1,904 minutes estimated remediation effort, 6.1% duplicated lines. Initial Sonar combined coverage was 75.9% (81.8% lines, 59.6% branches); backend-only JaCoCo was 81.54% lines and 56.02% branches. Angular initially ran 51 tests.

The initial gate was OK with no new-code conditions evaluated. That first-run result does not prove the overall code has no defects. The next analysis correctly failed the unchanged gate: new coverage 68.2% versus 80%, duplication 30% versus 3%, and five new findings. That failed pass is retained as evidence.

Targeted fixes include:

- Gateway session fails closed with explicit 503 if CSRF infrastructure is missing, instead of a possible null dereference; reactive tests cover missing/present token providers and no-store responses.
- Numeric Event allocation rejects missing/corrupt SQL values and guards capacity before arithmetic; tests verify no allocation writes after failure and allocation above existing IDs.
- Angular `ngOnInit` returns void and runs the internally caught asynchronous initialization; tests verify lifecycle and ownership-loading completion.
- Participant overlay has keyboard Escape support; existing visual styling is retained.
- Projection metrics assertions first require nonempty collections so an empty meter/tag list cannot accidentally pass.
- OpenAPI descriptions use service-specific responsibilities instead of deeply nested copied Event-specific conditions in unrelated services. Tests inspect actual generated contracts and error responses.
- Aggregate tests cover absent/blank IDs and descriptions, length/date/money boundaries, zero cost and same-day Events. Logistics tests cover invalid/nonfinite values, archive clearing reservation and backend-supported zero quantity/price.

One pre-existing `java:S6863` finding concerns HTTP 202 from the GET query endpoint while its projection is pending. That behavior is part of the established CQRS API contract and client polling mechanism. It has not been bypassed, suppressed or changed to fabricate a projected result. It remains visible for manual rule/contract review.

Remaining coverage priorities include successful Axon command/query orchestration and interruption/error branches, malformed cross-service batch/identity responses in Statistics and ParticipantDirectory, and resilience/fallback variants. Isolated unit coverage does not prove Axon Server integration; the previous runtime acceptance evidence remains separate. Sonar Community Build reports limited security analysis; zero reported vulnerabilities/hotspots is not a comprehensive security audit. npm audit findings are dependency findings and are distinct from Sonar source-code findings; no broad automatic dependency upgrade was applied.

## Soutenance sequence

1. Open the dedicated dashboard and explain the separation from the monolith and existing Sonar infrastructure.
2. Show the immutable image version and project key, then analysis history with baseline, failed improvement and final evidence.
3. Open Reliability/Issues: explain the real null-safety fixes and the remaining CQRS HTTP-status contract finding.
4. Open Coverage, switch between overall and new code, and inspect an uncovered business branch. Open the aggregate JaCoCo HTML and a per-service report to explain line versus branch coverage.
5. Show actual Surefire/Angular execution counts and LCOV mapping evidence. Explain that percentages are not proof of every failure scenario.
6. Show the unchanged Quality Gate conditions and actual verdict; never describe a failed gate or limited first-run gate as a full pass.
7. Open Angular/Eureka/Prometheus to confirm quality analysis is independent of the still-running secured, persistent, recovery-supervised application.

## Actual final verification, 10 December 2026

| Measure | Initial | Final |
| --- | ---: | ---: |
| Backend tests | 82 | 115 |
| Angular tests | 51 | 52 |
| Sonar imported tests | 82 | 167 |
| Bugs | 7 | 1 |
| Code smells | 217 | 180 |
| Vulnerabilities / hotspots | 0 / 0 | 0 / 0 |
| Estimated remediation effort | 1,904 min | 1,509 min |
| Sonar line coverage | 81.8% | 83.3% |
| Sonar branch coverage | 59.6% | 66.1% |
| Sonar combined coverage | 75.9% | 78.9% |
| Duplicated lines | 6.1% | 5.5% |
| Backend JaCoCo lines | 81.54% | 85.98% |
| Backend JaCoCo branches | 56.02% | 63.68% |

Final Quality Gate: **OK**. Conditions actually evaluated: new coverage **94.5% >= 80%**, new duplication **2.51256% <= 3%**, new violations **0**. Final scans retained project version `improved`, so the PREVIOUS_VERSION comparison remained the initial `baseline` analysis of 9 December. Analysis output labels were not used to reset that baseline. No profile/rule/gate condition or issue resolution was weakened. The failed intermediate analysis is retained.

### Per-service final JaCoCo coverage

| Service | Lines | Branches |
| --- | ---: | ---: |
| config-server | 33.33% | N/A (no branches) |
| eureka-server | 33.33% | N/A (no branches) |
| api-gateway | 94.74% | 60.0% |
| events-service | 87.38% | 68.8% |
| participant-service | 95.74% | 60.0% |
| logistics-service | 67.53% | 60.0% |
| logistics-client | 87.76% | 73.21% |
| feedback-service | 92.78% | 62.2% |
| statistics-service | 82.83% | 54.49% |

All tests passed with zero skipped/failing/error backend cases. The aggregate contains **656 covered / 763 lines** and **391 covered / 614 branches** across all nine services. Angular raw coverage is **82.49% lines**, **75.79% branches**, and **27.39% functions**; low function coverage is not hidden. Its production build also passed.

npm audit separately reports **23 dependency findings: 19 moderate, 1 high, 3 critical**, including cross-spawn, tar, tinypool and Vitest. Those remain actionable dependency-upgrade work; Sonar's zero source vulnerabilities does not cancel them. No `npm audit fix --force` or unreviewed framework upgrade was performed.

Read-only runtime verification confirmed unchanged recovery-pinned JAR hashes, the same running application generation, live supervisor, **10/10 Prometheus targets UP**, and all **seven real Axon histories** preserved. No application Stop/Start, database migration, business write, volume reset or monolith startup occurred. Backend source fixes require a future approved rebuild/deployment cycle to become active in the running JVMs.

Scanner warnings include reactor JAR dependencies not installed during the test-only lifecycle, preview-parser warnings, and aggregate report entries outside a particular module. Per-module reports and weighted totals were validated; the parent explicitly references the microservices aggregate to prevent fallback to monolith coverage. Raw logs preserve these warnings. Frontend generic execution imports all 52 tests and source LCOV mappings are retained. Security analysis is limited by the Community edition.

Evidence: [sanitized before/after analysis and remaining issues](evidence/quality-20261210.json), [actual baseline dashboard](evidence/sonarqube-baseline.png), [actual final dashboard](evidence/sonarqube-final.png). The source fingerprint identifies the analyzed worktree, which includes the previously completed but uncommitted frontend redesign. The selective quality commit must not be mistaken for a clean export of that entire worktree.

Jira: KAN-26. Jenkins execution and deployment of backend fixes are explicitly not claimed. No interactive testing center was started.

## Milestone file inventory

- `.gitignore`
- `docs/MICROSERVICES-APPLICATION-GUIDE.md`
- `docs/MICROSERVICES-QUALITY.md`
- `docs/evidence/quality-20261210.json`
- `docs/evidence/sonarqube-baseline.png`
- `docs/evidence/sonarqube-final.png`
- `frontend/angular.json`
- `frontend/package-lock.json`
- `frontend/package.json`
- `frontend/pom.quality.xml`
- `frontend/src/app/features/event-editor-lifecycle.spec.ts`
- `frontend/src/app/features/event-editor.component.ts`
- `frontend/src/app/features/management/app.component.html`
- `microservices/Jenkinsfile.quality`
- `microservices/api-gateway/pom.xml`
- `microservices/api-gateway/src/main/java/tn/fst/gateway/GatewaySessionController.java`
- `microservices/api-gateway/src/test/java/tn/fst/gateway/GatewaySessionControllerTest.java`
- `microservices/config-server/pom.xml`
- `microservices/coverage-report/pom.xml`
- `microservices/eureka-server/pom.xml`
- `microservices/events-service/pom.xml`
- `microservices/events-service/src/main/java/tn/fst/events/config/OpenApiConfiguration.java`
- `microservices/events-service/src/main/java/tn/fst/events/cqrs/EventIdAllocator.java`
- `microservices/events-service/src/test/java/tn/fst/events/cqrs/EventAggregateTest.java`
- `microservices/events-service/src/test/java/tn/fst/events/cqrs/EventIdAllocatorTest.java`
- `microservices/events-service/src/test/java/tn/fst/events/cqrs/EventProjectionTest.java`
- `microservices/feedback-service/pom.xml`
- `microservices/feedback-service/src/main/java/tn/fst/feedback/config/OpenApiConfiguration.java`
- `microservices/infrastructure/quality/compose.yml`
- `microservices/logistics-client/pom.xml`
- `microservices/logistics-client/src/main/java/tn/fst/logisticsclient/config/OpenApiConfiguration.java`
- `microservices/logistics-client/src/test/java/tn/fst/logisticsclient/FeignHttpTest.java`
- `microservices/logistics-service/pom.xml`
- `microservices/logistics-service/src/main/java/tn/fst/logistics/config/OpenApiConfiguration.java`
- `microservices/logistics-service/src/test/java/tn/fst/logistics/LogisticsHttpTest.java`
- `microservices/logistics-service/src/test/java/tn/fst/logistics/LogisticsValidationTest.java`
- `microservices/participant-service/pom.xml`
- `microservices/participant-service/src/main/java/tn/fst/participants/config/OpenApiConfiguration.java`
- `microservices/pom.xml`
- `microservices/scripts/Capture-QualityDashboard.ps1`
- `microservices/scripts/Convert-FrontendTestReport.py`
- `microservices/scripts/Initialize-QualityServer.ps1`
- `microservices/scripts/Invoke-QualityAnalysis.ps1`
- `microservices/scripts/Invoke-QualityTests.ps1`
- `microservices/scripts/Normalize-FrontendCoverage.py`
- `microservices/scripts/Summarize-QualityCoverage.py`
- `microservices/scripts/View-QualityCredentials.ps1`
- `microservices/scripts/capture-quality-dashboard.cjs`
- `microservices/statistics-service/pom.xml`
- `microservices/statistics-service/src/main/java/tn/fst/statistics/config/OpenApiConfiguration.java`
