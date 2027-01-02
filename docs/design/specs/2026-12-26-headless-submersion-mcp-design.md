# Headless Submersion for MCP

Date: 2026-12-26
Status: design, awaiting approval
Related: [#4225](https://github.com/submersion-app/submersion/issues/4225),
[in-app MCP server design](2026-11-01-mcp-server-design.md),
[MCP server final design](2026-11-04-mcp-server-final-pr-design.md)

## Intent

Let a diver keep Submersion available on a desktop without keeping its user
interface open. A headless process should keep the selected library synced and
serve the existing MCP interface so a remote client can reach it through the
diver's chosen secure tunnel or proxy.

The desired topology is:

```text
mobile / remote agent
        |
        | diver-owned authenticated tunnel or FastMCP proxy
        v
headless Submersion daemon
        |-- MCP tools and resources
        |-- one open library database
        `-- background cloud sync
```

This is a hosting mode for the user's own machine. It is not a Submersion
cloud service and it does not make the database directly reachable from the
internet.

## Goals

- Run on macOS, Windows and Linux without creating a visible Flutter window.
- Keep the selected library open and run the existing automatic cloud sync,
  including uploads, downloads, conflict handling and sync-device identity.
- Serve the same MCP tools, resources, authentication and write-preview rules
  as the in-app Agent Access feature.
- Allow a remote client to connect only after the user deliberately exposes
  the listener through their own network control (for example, a VPN or
  FastMCP proxy).
- Make startup, shutdown, lock contention, database migration and sync
  failures observable through structured logs and a small local status API or
  command.
- Ensure only one Submersion process writes a library at a time.
- Preserve the current desktop app as the supported interactive mode; the
  daemon is an additional mode, not a second implementation of the logbook.

## Non-goals

- A hosted relay, account service or Submersion-managed remote access.
- Listening on a LAN or public interface by default.
- Running on iOS or Android. Mobile background execution and a long-lived
  listener are platform-specific products and are outside this issue.
- Importing files, downloading dive computers, adding media, or showing UI in
  the daemon. Those remain interactive-app responsibilities.
- Running two writers against the same library, even if one happens to be the
  foreground app and the other is headless.
- Making the daemon an unrestricted SQL or filesystem server. The existing
  MCP boundary remains the data boundary.

## Proposed shape

Ship a separate native executable named `submersion-daemon` (the exact
packaging name is a release decision) from the same repository. It should be a
small Dart/Flutter native entry point that initializes the same platform
services as the desktop app, but does not construct `MaterialApp`, a router or
any window.

The daemon and the interactive app share feature and service code below the
presentation layer:

- `DatabaseService` opens the selected library with the same SQLCipher key,
  pragmas and Drift background connection. The daemon calls
  `initialize(allowSchemaUpgrade: false)`, so it never runs the foreground
  migration ladder; `SchemaUpgradePendingException` becomes the explicit
  `schema_upgrade_required` startup status.
- The existing `AgentServerSpec`, tool registry, repositories, write services,
  request authentication and loopback HTTP server provide MCP behavior.
- `SyncService` and `SyncInitializer` provide cloud sync and identity
  reconciliation.
- `SyncCoordinator` serializes MCP writes, sync merges and database swaps.

The daemon must not import `lib/app.dart` or use Riverpod providers that assume
widgets, a navigator, a `BuildContext`, or a mounted screen. Where the current
service is presentation-owned, extract a small application-service interface
and keep the existing provider as one adapter.

### Why a separate process

A `--headless` flag on the normal GUI executable looks small, but it leaves
window/plugin initialization, lifecycle callbacks, exit handling and UI-owned
providers in the startup path. It also makes service-manager installation and
diagnostics ambiguous. A separate entry point gives the OS a stable daemon
contract while allowing the MCP and sync cores to remain shared.

The first implementation may use the same native bundle and artifact as the
desktop release if the build can expose a second entry point reliably. It must
still have a distinct process mode and must not create a window as a side
effect.

## Library ownership and locking

Before opening the database, the daemon acquires an exclusive, atomic,
cross-process lock on a small file adjacent to the database using the native
exclusive-lock primitive for the platform. The lock handle—not merely the
metadata file—is held until Drift and SQLite have closed. The metadata records
the process id, start time, executable version and a random owner token for
diagnostics only. If the filesystem cannot provide the required exclusive
lock, startup fails closed.

The first lock-aware release must make the foreground app acquire the same
lock before opening a writable library. A live owner makes either process
refuse to start, with a message naming the owner and how to stop it. A crashed
owner needs no metadata-based deletion: the OS releases the primitive lock,
after which the next atomic acquire succeeds. A metadata file is replaced
only while holding the newly acquired lock, so pid reuse or a changed file can
never authorize a second writer. A future read-only inspection mode can be
considered separately.

Older app builds do not know this lock and therefore cannot safely share a
library with the daemon. The supported rollout is explicitly limited to an
installation whose GUI and daemon come from the lock-aware release; the
installer refuses to register a daemon against a library while an older GUI
build is present and the user must upgrade before using that library. The
daemon documentation also states that opening its library with an older build
is unsupported. This restriction remains until every supported writer
enforces the lock.

## Startup and shutdown

Startup is a state machine, reported both in logs and status:

```text
load config -> acquire lock -> open library -> reconcile identity
    -> resolve cloud provider -> start sync scheduler -> start MCP listener
```

The MCP listener starts only after the database and security prerequisites are
ready. A failure to resolve sync does not expose a half-initialized database;
it leaves the daemon in `degraded` status and retries according to the retry
policy, while the MCP server may remain available for local data access only
if the user explicitly enabled `serve_without_sync` (off by default).

Graceful shutdown is the reverse:

1. mark the daemon stopping and reject new MCP requests;
2. cancel the periodic timer, change-debounce timer and queued scheduler
   triggers;
3. stop the listener, then drain the already-running MCP/sync turns through a
   coordinator-owned active-turn future;
4. close Drift and SQLite before releasing the lock.

The drain has a bounded observation timeout for status reporting, but the
daemon never closes the database or releases the lock while a turn is active.
If the timeout expires, it enters `shutdown_blocked`, keeps the lock and
continues waiting without scheduling new work. A service manager may force
terminate it; that releases the OS lock, and the next start treats the prior
metadata as diagnostic only. This prevents a late timer or in-flight turn
from using a closed database.

SIGTERM, service-manager stop and console shutdown use this path. A forced
termination leaves the stale-lock recovery path for the next start.

## Sync behavior

The daemon starts from the same persisted sync settings as the interactive
app. It must not silently choose a different provider, account, encryption
key, device identity or library path.

When `autoSyncEnabled` is false, the daemon starts no sync scheduler. When it
is true, the startup sync also requires `syncOnLaunch`, matching
`_maybeSyncOnLaunch` in `lib/app.dart`; otherwise startup performs only the
identity reconciliation needed to open safely. Change events use the same
five-second post-change debounce as the app. A periodic reconciliation timer
runs only while auto sync is enabled and a provider is available, and uses a
conservative interval; it is not a replacement for the event-driven trigger.

Each sync runs through `SyncCoordinator.run`. MCP writes do the same, so a
remote write cannot race a cloud merge, restore, storage move or encryption
change. A sync result is persisted in a daemon status record/log with its
terminal status, timestamps, record and conflict counts, and a redacted error
class. Credentials, access tokens and SQLCipher keys never enter logs.

Interactive-only outcomes need an explicit daemon policy:

- first-contact or replaced-library adoption pauses and reports
  `awaiting_confirmation`;
- an encrypted sync needing a passphrase reports `awaiting_secret`;
- an expired interactive OAuth grant reports `authentication_required`;
- conflicts remain in the existing change/conflict model and are not silently
  discarded.

The daemon must never auto-adopt a replaced library or invent a credential.
The interactive app can resolve the state, after which the daemon retries.

## MCP transport and security

The daemon reuses the current Streamable HTTP MCP endpoint, but its default
bind remains `127.0.0.1`. Every request keeps the existing bearer token,
Host/origin validation and DNS-rebinding protection.

Remote access is intentionally a deployment concern. The daemon supports a
configured bind mode only when all of the following are true:

- the user explicitly enables `remote` mode in a local configuration file or
  service-manager environment;
- a non-loopback bind address is supplied explicitly;
- the bearer token is present and is never printed in status output;
- the startup log states the exact bind address and warns that traffic must be
  protected by the user's tunnel or proxy.

The safer first milestone supports loopback only and documents FastMCP
`mcp-remote`/VPN deployment. A direct public bind, TLS termination and
certificate management are out of scope. If remote mode is implemented later,
it must add TLS or require a trusted reverse proxy rather than treating the
bearer token as the only network control.

The daemon has no browser UI, so the Origin allow-list is empty by default.
Host validation remains enabled for loopback and for an explicitly configured
reverse-proxy host. The token store must be usable without a widget tree and
must preserve the desktop app's token, so turning the daemon on does not
invalidate an interactive client.

## Configuration and service installation

Configuration is per library and should be a versioned file next to the
existing per-device preferences, with command-line flags allowed only for
non-secret overrides. Secrets stay in the platform secure store or are
provided through the service manager's secret mechanism; they are not put in
the file or process arguments.

Initial settings:

| Setting | Default | Notes |
| --- | --- | --- |
| library path | current default library | Must resolve to the same path the app would open |
| MCP enabled | off | Explicit opt-in |
| serve without sync | off | If false, provider-resolution failure keeps MCP stopped; if true, local MCP reads/writes may serve in `degraded` status |
| bind address | `127.0.0.1` | No LAN exposure by default |
| port | existing Agent Access port | Must reject conflicts clearly |
| sync enabled | persisted auto-sync setting | No provider or account substitution |
| sync interval | 15 minutes | In addition to change-triggered sync |
| confirmation for writes | on | No dialog exists, so daemon policy is deny or an explicit non-interactive allow setting |

The installer may offer launch-at-login/service-manager registration, but it
must not silently install a persistent daemon. Provide documented commands for
install, start, stop, status and uninstall on each desktop platform.

## Write confirmation policy

The interactive app's confirmation dialog cannot work headlessly. The default
daemon policy therefore rejects writes that require confirmation with a clear
MCP error. To support unattended use, the user may explicitly set
`confirm_writes=false` in the daemon configuration; this is a separate
per-daemon setting, is shown by status, and still retains the existing
preview-then-apply protocol and change-log attribution.

The daemon must never infer consent from the presence of a valid bearer token.
The client must still call preview before apply, and the apply path must use
the same repository rules, `SyncCoordinator` turn and change-log source as the
interactive app.

## Observability and recovery

Provide:

- structured rotating logs with redaction;
- `status` output containing process, library, lock, MCP, sync and last-error
  state;
- a health check that returns non-zero when the daemon is not serving or is
  awaiting a required user action;
- bounded retry with exponential backoff for network and provider failures;
- a way to reload configuration without opening a second writer;
- explicit recovery instructions for stale locks, schema upgrades, auth,
  passphrases and replaced libraries.

Schema upgrades remain an interactive-app responsibility in the first version.
The daemon should stop with `schema_upgrade_required` rather than attempting a
migration in a background service. The user opens the desktop app once,
allows the upgrade, closes it, and then restarts the daemon.

## Phased delivery

1. Extract the MCP and sync bootstrap seams so they can run without widgets;
   add a daemon lifecycle harness and lock tests.
2. Ship a loopback-only daemon with status, logs, persisted token and the
   existing MCP tool surface. It runs sync only when the persisted provider is
   headlessly resolvable.
3. Add launch-at-login/service-manager packaging and recovery documentation.
4. Evaluate explicit remote bind or proxy integration only after the local
   daemon has exercised lock, restore, schema, auth and conflict paths in real
   desktop service environments.

## Acceptance criteria

- Starting the daemon while the GUI owns the library fails safely; starting
  the GUI while the daemon owns it fails safely.
- A daemon started with an existing library can sync a change from another
  device and expose it through MCP without the GUI running.
- A remote MCP client can use the daemon only through an explicitly configured
  tunnel/proxy and a valid bearer token.
- A daemon MCP write is previewed, attributed to the daemon/client, serialized
  with sync and visible to the next interactive app launch.
- Shutdown closes the database and releases the lock; restart recovers after a
  crash without corrupting or silently replacing the library.
- No credentials, keys, media paths or unrestricted SQL escape through status,
  logs or MCP responses beyond the existing Agent Access contract.
