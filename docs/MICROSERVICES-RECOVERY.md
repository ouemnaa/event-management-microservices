# Windows application recovery

## Scope and architecture

The official `Start-Application.ps1` starts a hidden, run-scoped PowerShell supervisor only after startup, Gateway readiness, Axon history and persistent-storage checks succeed. It supervises the ten launcher-owned Java microservice processes (including Config/Eureka/Gateway and both Logistics instances). It does not supervise MySQL80, Angular's development server, unrelated Java processes or unrelated containers. Native telemetry processes retain launcher Stop ownership but are outside the Java recovery policy.

```mermaid
flowchart LR
 Launcher[Official launcher] --> State[Run and process identity state]
 Launcher --> Private[Windows DPAPI launch records]
 Launcher --> Supervisor[Recovery supervisor]
 Supervisor --> State
 Supervisor --> Private
 Supervisor --> Java[Owned Java processes]
 Supervisor --> Health[Actuator and Eureka readiness]
 Supervisor --> Logs[Recovery JSONL and per-attempt logs]
 Stop[Official Stop] --> Lock[Shared ownership mutex]
 Supervisor --> Lock
 Lock --> Disable[Persist recovery disabled before termination]
```

Each Java launch records PID, UTC start ticks, executable path and service URL in `target/application-state.json`. The exact arguments, working directory and effective inherited environment are serialized as **one Windows-DPAPI-encrypted SecureString**, under ignored `.application/recovery/<run>/<service>.clixml`. Environment values and credentials never enter the JSON state or recovery log. Only the same Windows account/machine can decrypt these records. Protect the local Windows account and directory: DPAPI is not an identity server or protection from that account itself.

The supervisor verifies the launch record's service/run/executable and SHA-256 of the original JAR before restarting. It restores the original environment temporarily in its own process; new credentials/configuration require an explicit application relaunch. It never reconstructs a running legacy process's unknown environment. **The existing application must be restarted once with the new launcher to activate recovery.**

## Recovery policy

- Check ownership every nominal two seconds; health/discovery checks run separately and can increase observed cycle time during widespread outages. Detection latency is measured, not promised as an exact two-second deadline.
- An unexpected missing process enters backoff: 2, 4, then 8 seconds. At most **three restart attempts per process per application run**, including unsuccessful starts. A healthy interval does not reset this budget. Exhaustion is visible and requires operator review/relaunch.
- A reused PID/start-time/executable mismatch is never terminated. If the intended service port is occupied, recovery fails closed and marks the entry exhausted. It does not evict the listener.
- New PID/start identity is recorded under the shared lock immediately after spawn. Stop disables recovery using that same lock before terminating anything. Readers use bounded retries around Windows file replacement; state writes use replacement files rather than truncating the current JSON.
- `ready` means Actuator `UP` plus the correct service/port registered `UP` in Eureka (Config checks health; Eureka checks its registry endpoint). `starting` becomes `degraded` after 120 seconds without readiness. A live unhealthy JVM is **not killed**; health restoration returns it to `ready` automatically.
- Unexpected exit code zero is also recovered. No business API write is replayed. Retry/circuit breakers remain separate from process recovery.
- The supervisor is not a Windows Service and has no second watchdog. Its own death is visible through PID/heartbeat in launcher Status. Windows logout/reboot requires an explicit launcher Start; this milestone does not install scheduled tasks or boot services.

## Docker infrastructure

The existing Axon/Prometheus/Grafana/Zipkin Compose services now declare `restart: "on-failure:3"`. This is bounded daemon-managed recovery after nonzero container exits. It does not restart healthy-but-unhealthy-marked containers, react to exit zero, or auto-start a deliberately stopped stack on daemon boot. Docker's successful-running period affects its internal retry counter, unlike the strict Java per-run budget. See [Docker restart-policy documentation](https://docs.docker.com/engine/containers/start-containers-automatically/).

The launcher still validates project labels, saved container IDs and pinned volumes before stopping owned containers. No `down -v`, volume deletion, prune or unrelated infrastructure change is introduced. Changing Compose restart policy takes effect at the approved next startup; containers may be recreated but must mount the exact same validated external volumes. The Java supervisor does not run `docker restart` or compete with Docker's policy.

## Database outage behavior

MySQL80 remains externally managed and is never stopped/restarted by the supervisor. Existing Hikari pools use connection/validation timeouts; database connection failures are mapped to explicit errors (for example Logistics `DATABASE_UNAVAILABLE`, HTTP 503). The supervisor reports degraded health while leaving live JVMs intact, allowing their pools to reconnect when MySQL returns. A process that exits while the database is unavailable has the same three-attempt budget; it may exhaust it before a long outage ends, requiring explicit operator recovery.

Existing `Verify-Logistics.ps1` provisions its own disposable MySQL under `target/`, stops that owned instance, verifies fallback/retries, restarts it using the same data directory and checks retained records. `Verify-Observability.ps1` contains a similar isolated database-outage scenario. These scripts use fixed ports that conflict with the running application's Config/Eureka; do not run them concurrently or treat old results as new evidence. `DatabaseFailureHttpTest` verifies error mapping with a mocked repository, not live database recovery.

`Verify-DatabaseRecovery.ps1` adds a non-disruptive real-MySQL investigation: it uses the HikariCP and MySQL Connector/J JARs from the existing Logistics executable archive, a disposable loopback TCP proxy and SELECT-only identity queries. The proxy interrupts only its own probe connections, not application traffic. The same pool must reject the outage and reconnect to the same server/schema. This verifies a real pool/network recovery, not a MySQL daemon crash or the full application datasource. No live MySQL shutdown or data reset is performed.

## Commands and observability

```powershell
# Normal launch after exporting existing credentials securely, as in the application guide.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Start
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Status
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Stop

# Isolated tests: only disposable fixture child processes are faulted.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ApplicationRecovery.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ApplicationStorage.ps1

# Read-only real MySQL/Hikari private-proxy outage probe (no application disruption).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-DatabaseRecovery.ps1

# Live baseline only: reads APIs, health, owned identities and history fingerprints.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationRecovery.ps1 -Mode Prepare

# Disruptive modes: run ONLY after explicit user approval.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationRecovery.ps1 -Mode Activate -ApproveDisruption
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationRecovery.ps1 -Mode Crash -ApproveDisruption
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationRecovery.ps1 -Mode IntentionalStop -ApproveDisruption
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationRecovery.ps1 -Mode Final
```

Status shows PID ownership, recovery state/attempts, supervisor identity and heartbeat. Run logs include `recovery.jsonl`, `recovery-monitor.err.log` and `<service>-recovery-<attempt>.log/.err.log`. Events include `exit-detected`, `restarted`, `ready`, `degraded`, `exhausted`, `blocked-port`, `restart-failed` and supervisor termination. Logs intentionally omit exception messages that could contain configuration/credentials. Error type/ID and script line are recorded for supervisor failures.

`Activate` verifies all four database accounts, the Gateway account and storage before an official Stop/Start. `Crash` faults Events and one Logistics replica, checks real dependent requests, recovery, Eureka and two-instance balancing, and measures crash-to-detection, crash-to-spawn and crash-to-ready. `IntentionalStop` verifies no respawn for 35 seconds, then starts the application again. Each disruptive phase persists its intent first and refuses blind replay after a partial failure. Inspect state/logs before attempting manual resumption. No script deletes business records, schemas or volumes.

Baseline hashes cover existing Events, Participants, Logistics and every actual Axon history. Run browser regression separately after the preservation checks; the existing authenticated `Verify-GatewaySecurity.ps1` creates identifiable records, so running it before baseline comparison would intentionally change the dataset.

## Verification status

The user approved exactly two official Stop/Start cycles and controlled crashes of Events and one Logistics replica. The first startup activated recovery; the second verifies intentional Stop and restores the application. MySQL80 was never stopped.

Isolated tests: **19 recovery checks** and **24 existing storage guards** passed. A read-only real MySQL/Hikari private-proxy outage test passed: **29 ms** reconnect after restoration, same pool and server/schema. Angular regression: **51 tests passed**.

| Faulted process | Crash to detection | Crash to replacement spawn | Crash to health + Eureka ready |
| --- | ---: | ---: | ---: |
| Events | 0.910 s | 3.817 s | 32.497 s |
| Logistics replica | 0.041 s | 3.171 s | 23.104 s |

Both replacements were started automatically by the supervisor. Statistics returned explicit 503 during Events failure and recovered. The surviving Logistics replica continued serving traffic, but stale Eureka entries also produced transient 503 responses; this is **not zero-loss failover**. Two-instance balancing returned after recovery. All Events/Participants/Logistics API fingerprints and all six Axon history fingerprints remained unchanged.

Official Stop disabled the supervisor and no owned process respawned for **35 seconds**. All four owned Docker services were inspected and had `on-failure` with maximum retry count 3. Their process-crash behavior was not separately fault-tested.

One live acceptance assertion initially miscounted PowerShell properties even though all six history hashes matched. It was corrected and the already-active run confirmed read-only with `ConfirmActivation`; activation was not repeated. Raw evidence retains this failed assertion, explicitly classified as a corrected verifier defect.

Final restored-application acceptance passed: **86 passing assertions**, including all ten service health/Eureka checks, ten Prometheus targets UP, unauthenticated Gateway rejection, authenticated business access, original Axon connection and pinned-volume identity. The raw evidence also retains the one corrected verifier assertion described above; it is not counted as passing.

Angular's **51 tests** and production build passed on this milestone. No Spring application source/dependency changed, so the prior milestone's 82 Maven results are historical, not a new execution here. The standalone Java database probe compiled against the actual packaged Hikari/MySQL libraries and executed successfully.

The final real Edge/browser + API regression passed **40 checks**, covering login rejection/sign-in/sign-out, CSRF, six Swagger contracts, CQRS creation/update/history, Participants, registrations, resource association/reservation and cost **41.25**, Feedback/ratings, duplicate conflict, dashboard agreement, balancing, rate limiting and recovery. No browser exceptions occurred; business requests used the same-origin Gateway proxy. All five supported cleanup actions passed. Identifiable immutable CQRS test Event **7** remains because deletion is unsupported. Original histories remained intact. These test-data changes occurred after the preservation baseline checks.

Results: [sanitized acceptance evidence](evidence/application-recovery-20261209.json). Full local manifests/screenshots are under ignored `.application/recovery-verification/` and `.application/recovery-browser-verification/`.

Jira: KAN-22 acceptance completed, under KAN-7. The parent remains subject to its other acceptance criteria. No push is performed.

## Milestone files

- `microservices/scripts/Start-Application.ps1`: capture launch records, start supervisor, safe Stop and observable Status.
- `microservices/scripts/ApplicationRecovery.ps1`: locks, state, ownership, DPAPI records, restart and readiness primitives.
- `microservices/scripts/Watch-Application.ps1`: bounded run-scoped Java supervisor.
- `microservices/scripts/Test-ApplicationRecovery.ps1`: disposable-process recovery and safety tests.
- `microservices/scripts/Verify-ApplicationRecovery.ps1`: phased actual-application acceptance and timing evidence.
- `microservices/scripts/Verify-DatabaseRecovery.ps1`: SELECT-only real pool/network recovery investigation.
- `microservices/scripts/probes/DatabaseRecoveryProbe.java` and `database_fault_proxy.py`: disposable database probe helpers.
- `microservices/infrastructure/{axon,observability}/compose.yml`: bounded owned-container restart policies.
- `docs/MICROSERVICES-APPLICATION-GUIDE.md`, this guide and `docs/evidence/application-recovery-20261209.json`: usage and verification.

Pre-existing frontend redesign and demo-data preview changes are outside this milestone and must not enter its commit.
