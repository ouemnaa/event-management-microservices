# Consolidated develop baseline

For the subsequent runnable Logistics slice and its current verification, see [MICROSERVICES-LOGISTICS.md](MICROSERVICES-LOGISTICS.md). The integration record below describes the earlier baseline.

Integration date: 2026-12-06. Remote references were refreshed before integration.

## Included functionality

- Existing events, participants, logistics, statistics and static dashboard from develop.
- Feedback branch 4c1c5b5: feedback entity, rating validation, completed-event and registration checks, duplicate protection, REST APIs, tests, write DTOs and Angular dashboard/event details.
- Participant branch 3a24af1: participant and resource management screens integrated at `/management` in the primary Angular application. ISO date binding retained for event logistics queries.
- Logistics branch b85fdc2: logistics management, reserved filter and cost display integrated at `/logistics` in the primary Angular application.
- Logistics microservices branch 85eca8c: Config Server, Eureka, Gateway, logistics service and Feign/resilience client under `microservices/`.
- Event branch 07c1c1a: statistics controller test using a handwritten service fake.
- Event microservices branch f0d39fb: Java 17 baseline adopted. No extracted event service exists on that branch.
- Main branch: documentation and visual assets.

The feedback branch is merged with history. Useful files from divergent participant/logistics/event branches were selectively integrated; those entire branch tips are not marked merged. Their alternative CI/infrastructure implementations were not imported.

## Deliberate conflict resolutions

Keep develop's existing Jenkins, ci and platform configuration. Feature branches contain conflicting AWS Academy, Terraform and deployment implementations; overwriting the existing platform would regress its fixes. Existing fix branches, initial setup, AWS Academy and statistics branch tips are already ancestors of the original develop.

Keep the existing patched Boot 2.7.18 monolith dependencies and raise its Java compilation target to 17. Do not replace its dependency versions with older feature-branch versions or add an unused Spring Cloud BOM to the monolith. The imported microservices retain their separate Boot 4.0.9 / Cloud 2025.1.4 POMs.

Keep feedback write-request DTOs and existing JSON response contracts; the participant branch's competing controller/mapper rewrite is not required for its screens to work. Keep existing logging rather than replace it with competing Log4j2 setup.

The primary Angular app combines all three interfaces. Original participant/logistics frontend snapshots are also retained under `frontends/` for reference; use `frontend/` for ongoing development.

The Config Server's author-specific absolute Windows path is replaced with `CONFIG_REPO_LOCATION`, defaulting to `file:./microservices/config-repo` when launched from the repository root. New Angular services use the shared API_BASE_URL token and local proxy.

## Run the main application

Use Java 17. Configure MySQL through SPRING_DATASOURCE_URL, SPRING_DATASOURCE_USERNAME and SPRING_DATASOURCE_PASSWORD, or use the existing Docker Compose setup. The compose build expects a prebuilt JAR.

```powershell
.\mvnw.cmd verify
.\mvnw.cmd spring-boot:run
# In a separate terminal:
cd frontend
npm ci
npm start
```

The Angular app runs on http://localhost:4200 and proxies `/events` to port 8089. Routes: `/dashboard`, `/events`, `/events/:id`, `/management`, `/logistics`. The original static dashboard remains at http://localhost:8089/events/.

## Logistics prototype

This remains an independently launched prototype, not a replacement for monolith logistics or its database. Build a component from the repository root using `.\mvnw.cmd -f microservices/<name>/pom.xml package`. Start Config Server (8888), Eureka (8761), logistics-service (8081), logistics-client (8083) and Gateway (8080) in separate terminals. For Config Server, launch from the root or set CONFIG_REPO_LOCATION to an absolute file URI. Set datasource credentials through environment variables; the imported configuration expects MySQL on port 3307 and schema logistics_db.

Full distributed runtime behavior requires MySQL and the infrastructure services. Packaging checks alone do not verify resilience, discovery or load balancing. Zipkin and Axon/CQRS remain future assignment work.

## Validation

- Root Maven verify: 170 tests, no failures/errors; executable JAR packaged.
- Config Server Maven verify: passed, including context test.
- Eureka, Gateway, logistics-client and logistics-service: package passed with tests skipped because runtime dependencies are not provisioned by this integration.
- Primary Angular production build: passed. Frontend tests: 14 passed across 3 files.

No remote branches were pushed, deleted or rewritten. Deployment infrastructure was not applied.
