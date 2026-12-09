# Axon persistence and application lifecycle stability

## Root cause and scope

The previous launcher generated `events-application-<new GUID>` on every Start. Compose's implicit volume names include its project name. Therefore a complete Stop/Start could attach newly created Axon volumes while retaining the previous MySQL projections and numeric aggregate identities. The same problem affected the Grafana SQLite database and Prometheus TSDB. Native observability also selected a new run-specific data directory each time.

The fix adopts existing storage **in place**. No volume is renamed, copied over, deleted, reset or merged. The image/dependency versions, business APIs and frontend changes are preserved. No automatic service recovery, Gateway security, SonarQube or visual testing center is included.

## Inspected installation, before any lifecycle change

Read-only inspection on 9 December 2026 found:

- Official state: `target/application-state.json`, running since the `application-20261209-123217` launch.
- Axon project: `events-application-f83f27e141-axon`; container ID begins `252ecdd6a2ed`.
- Observability project: `events-application-f83f27e141-observability`; all four infrastructure containers healthy.
- Axon image: `axoniq/axonserver:2025.2.1`.
- Event segment: `/axonserver/events/default/00000000000000000000.events`.
- Snapshot segment: `/axonserver/events/default/00000000000000000000.snapshots`.
- Axon configuration database: `/axonserver/data/axonserver-configdb.mv.db`.
- Existing logical Event IDs: 1, 2 and 3, with actual corresponding Axon histories. The snapshot segment exists; this does not establish that application aggregate snapshots have been generated inside it.
- MySQL server UUID: `fb89a663-c15a-11ef-8b2a-dc97ba214c73`. Four separate business schemas and service-specific active accounts were inspected read-only.
- MySQL contained three projected Events/identities, one allocator, one tracking token, nine archived Participant records, eight archived Logistics records, no registrations/associations and no Feedback at the inspection baseline.
- Tracking processor: `event-read-model`, segment 0, `GlobalSequenceTrackingToken`. Its token's global index was 7 before the lifecycle test Event.

The earlier Docker HTTP 500 report is historical. Docker responded normally during this inspection. Restricted shell attempts can still receive Docker named-pipe permission errors; authorized Docker checks were performed in the user's execution context.

Local inspection evidence is `.application/storage-before.json`. The adopted identity is `.application/storage.json`, ID `bfd8ef52-a089-4f77-b3db-9adf89e10341`. These machine-local files are ignored by Git and live outside Maven's `target` directory.

## Before/after storage configuration

| Data | Before | After |
|---|---|---|
| Compose project | New project name on every Start | Reuse the explicitly adopted project |
| Axon configuration DB | Project-scoped `axon-data` | Existing volume pinned by name, creation timestamp and driver |
| Axon events and snapshots | Project-scoped `axon-events` | Same existing event volume, declared external |
| Axon config/plugins/extensions/log | Anonymous image volumes | Same existing anonymous volume IDs bound explicitly as external volumes |
| Grafana | New project-scoped database on a new launch | Existing Grafana data volume retained |
| Prometheus | New project-scoped TSDB on a new launch | Existing Prometheus data volume retained |
| Native telemetry | Run-specific paths | Adopted paths reused; missing paths fail instead of creating replacements |
| MySQL | Existing databases | Same server UUID, schema and account bindings; no migration or initialization |
| Stop | Project-wide Compose stop | Validate allowed project/files and container identities, then stop only those containers; no removal commands |

### Exact adopted volumes

| Mount | Existing volume reused |
|---|---|
| `/axonserver/data` | `events-application-f83f27e141-axon_axon-data` |
| `/axonserver/events` | `events-application-f83f27e141-axon_axon-events` |
| `/axonserver/config` | `d41b578077c4d850c5b8ab83886f4bcf63cc6322f8ebe8d7cace83f1474463ca` |
| `/axonserver/plugins` | `e8abd2ff2e894aae6de53284f3072ed6aba655636b0e3f80774f181cdad72ff8` |
| `/axonserver/exts` | `04ceea97fdd51b8f338fe0a5d2b988ae7da58c9c4e2e3ca5901ab8fc932c757f` |
| `/axonserver/log` | `27ba7fa5c525ead156778a51ce9733b2a3f3b0fb3f04a8c66cb5840dbc410db9` |
| `/var/lib/grafana` | `events-application-f83f27e141-observability_grafana-data` |
| `/prometheus` | `events-application-f83f27e141-observability_prometheus-data` |

The base Compose files remain unchanged for existing isolated verification scripts. The official launcher adds `persistent.compose.yml` overlays. These specify `external: true` with required names supplied from the storage manifest, so Compose cannot create a replacement if a pinned volume is missing.

## Startup and ownership safeguards

Before starting application processes, the launcher validates:

1. Storage manifest version, repository identity and required database/volume bindings.
2. Existing volume names, creation timestamps and drivers. Recreating an empty volume with the same name is rejected.
3. MySQL server UUID/schema/account identity for all four services, using their existing credentials.
4. Database URL/host/port and Axon context consistency with the adopted installation.
5. Native versus Docker telemetry mode. The launcher cannot silently switch to a new telemetry database.

After starting the backend, before reporting successful application readiness, it validates pinned creation-event identifiers and actual creation/update history for **all projected CQRS Events**, including Events created after adoption. Missing history or disagreement with the projected metadata fails startup. Axon endpoint/context variables are set from the pinned manifest.

PID checks still require PID, process creation ticks and executable path. Docker Stop validates its entire plan before stopping processes, restricts allowed Compose paths/projects/services, and checks saved container IDs when available. It never invokes `down -v`, `volume rm`, prune, database deletion, MySQL80 termination or unrelated process cleanup.

Containers have a 30-second graceful stop timeout. Native Java process shutdown retains the existing Windows process-stop mechanism; committed projection/checkpoint transactions remain in MySQL. This milestone is persistence validation, not process supervision or automatic recovery.

## Operating commands

Run at the repository root. Existing service credentials must be available in the invoking process.

```powershell
# Read-only inspection of the known running installation.
# MYSQL_ADMIN_PASSWORD is needed only for read-only SQL inspection/backups.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-ApplicationStorage.ps1 -Mode Inspect

# Adopt exactly the inspected running installation. Refuses to overwrite a manifest.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-ApplicationStorage.ps1 -Mode Adopt

# Read-only Docker identity/mount and Axon history validation.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Initialize-ApplicationStorage.ps1 -Mode Validate

# Normal lifecycle: same persistent storage on every invocation.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Start
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Status
# Stop only after approval when another session is using the application.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Start-Application.ps1 -Mode Stop
```

`-StorageFile` selects a reviewed storage manifest, independently of `-StateFile` (process/log ownership). Preserve both, and keep matching database backups. Never solve a mismatch by deleting the manifest, choosing a new Compose project or initializing an empty event store.

For a genuinely new installation, provision the four empty schemas/accounts explicitly, then use `Initialize-ApplicationStorage.ps1 -Mode Create -ConfirmNewEnvironment`. This mode verifies that **every existing table in all four schemas is empty**, then explicitly creates new volumes once and saves their identities. It refuses existing business data or an existing manifest. Do not use it for the installation inspected above. No fresh-store creation was executed during this milestone's preparation.

The isolated `Verify-Application.ps1` partial/native verifier now supplies its own storage manifest. `-Mode NewNative -StorageFile <separate path>` creates a separate native-only profile after inspecting its database identities; it cannot select an Axon store or overwrite the default full-application manifest. Switching between existing native/Docker data requires a separate reviewed migration, not an implicit mode change.

### Secure credential handoff

The supplied administrator password authenticated as MySQL `root`, but not as the running application's `events` account. The actual application continues to use `events`, `participants`, `logistics` and `feedback`; no account reset or root substitution is allowed.

In the original launcher terminal, where the four service password variables are available:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Save-ApplicationCredentials.ps1
```

This exports Windows DPAPI-protected SecureStrings to ignored `.application/credentials.clixml`, readable only with the same Windows user/machine protection. Secrets are never printed or placed in command-line arguments, Git, launcher state or evidence JSON. Grafana's existing configured credential can be reused in memory from its owned container; no administrator reset is performed. The verifier restores process environment values when finished.

## Reproducible live acceptance

```powershell
# Isolated tests: no real database/container/process touched.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Test-ApplicationStorage.ps1

# Actual Gateway commands + SQL/Axon baseline. Does NOT stop the application.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationPersistence.ps1 -Mode Prepare

# Only after explicit approval and validation of existing service credentials:
powershell.exe -NoProfile -ExecutionPolicy Bypass -File microservices/scripts/Verify-ApplicationPersistence.ps1 -Mode Restart -ApproveStop -Restarts 2
```

Prepare creates one identifiable `LIFECYCLE-VERIFY-*` Event through Gateway, updates it, waits for its real projection, compares its numeric/aggregate identity and sequence directly in MySQL, and records actual immutable history. It captures hashes of all business rows (including archived records), allocator/identity mappings, the tracking token and historical Prometheus samples.

Restart validates credentials **before stopping**, then performs two complete official-launcher Stop/Start cycles. Between Stop and Start it captures coordinated SQL dumps and compressed binary copies of stopped Axon data/events/config/plugins/extensions, preserving event and snapshot segments. These are backups, not a tested restoration. Only the existing owned container is read; no backup helper containers or temporary Docker volumes are created.

Each round verifies exact persistent volumes, service health, Eureka registrations including both Logistics instances, ten Prometheus targets, historical metrics, Grafana dashboard/datasource identities, existing SQL row hashes, tracking tokens and identical Event history. It then updates the same aggregate again and verifies the new history sequence and MySQL projection. Frontend source hashes must remain unchanged. The identifiable Event is retained because CQRS deletion is unsupported.

Evidence is `.application/lifecycle-verification/results.json` and per-round logs/backups beside it. A failed or uncertain operation sets `failed-requires-review`; the script refuses a blind repeat. Inspect actual history and saved evidence before recovering an interrupted run. Backups and data fingerprints are local-only, not committed.

## Actual results and Jira status

Preparation executed successfully:

- PowerShell parser checks passed.
- **24 isolated storage/ownership/history guards passed.** Evidence: `target/storage-guards-20261209-201045/results.json`.
- Both merged Compose configurations resolve all **eight existing external volume identities** correctly; no Compose startup was invoked.
- Live adopted mount/history validation passed while the application remained running.
- Real lifecycle Event **#4**, aggregate **`94263c74-843b-4688-8b10-d6979b64eb91`**, was created and updated through Gateway.
- Actual history identifiers: creation **`379f6734-eab2-4a7b-8698-1e146be8e53a`**, update **`7e891381-2398-49e0-b5df-5cdb0b7730f9`**; sequences 0 and 1.
- MySQL projection matched the accepted metadata, aggregate identity and sequence 1; budget **250.50 DT**.
- **Four live preparation assertions passed.** Application remains running. No restart has yet been executed or claimed.

Full two-cycle restart acceptance: **pending explicit stop approval and the existing service-account credential handoff**. Do not mark this milestone Done based only on preparation checks.

- **KAN-15**: In Progress; root cause, inspected storage and planned live acceptance recorded.
- **KAN-31**: In Progress; actual restart/durability evidence pending.
- **KAN-16**: Not completed by this milestone. Coordinated backup capture does not satisfy its separate isolated restore/reconstruction acceptance criteria.

## Remaining boundaries

- Storage identity pinning is not disaster recovery, an immutable external backup or protection against manual writes into an existing volume.
- Application history/snapshots and checkpoints must be backed up together with all four business databases while writers are stopped. Do not restore only MySQL or only Axon into a live installation.
- Prometheus retains its configured seven-day history; persistence does not override retention.
- Zipkin remains in-memory by the existing design and is not made persistent here.
- Shared MySQL80, unrelated Docker volumes/containers and frontend changes are outside the lifecycle stop plan.
- No Gateway security, SonarQube, watchdog/restart policies or visual testing-center work is included.

## Milestone files

- `.gitignore` (ignore machine-local persistent identity, credential bundle and backups).
- `microservices/infrastructure/axon/persistent.compose.yml`.
- `microservices/infrastructure/observability/persistent.compose.yml`.
- `microservices/scripts/ApplicationStorage.ps1`.
- `microservices/scripts/Initialize-ApplicationStorage.ps1`.
- `microservices/scripts/Save-ApplicationCredentials.ps1`.
- `microservices/scripts/Start-Application.ps1`.
- `microservices/scripts/Test-ApplicationStorage.ps1`.
- `microservices/scripts/Verify-ApplicationPersistence.ps1`.
- `microservices/scripts/Verify-Application.ps1` (isolated native profile compatibility).
- `docs/MICROSERVICES-APPLICATION-GUIDE.md`.
- `docs/MICROSERVICES-PERSISTENCE.md`.

Frontend files and the earlier `Initialize-DemoData.ps1 -PlanOnly` change belong to the previous milestone and must not enter the persistence commit.
