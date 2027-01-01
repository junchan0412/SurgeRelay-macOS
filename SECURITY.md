# Security Notes

Surge Relay is a local macOS utility that reads user-selected module sources,
converts them with an embedded Script-Hub-compatible engine, and publishes the
result to local Surge folders or GitHub repositories.

## Distribution Trust

Releases are signed with the fixed self-signed certificate
`Surge Relay Self-Signed Code Signing` and update packages are signed with
Sparkle 2 EdDSA signatures. Without Apple Developer ID notarization, the first
manual browser download can still receive macOS quarantine. Use the in-app
updater for later updates whenever possible.

There is currently no migration schedule for Apple Developer ID signing or
notarization. Fixed self-signed signing plus Sparkle EdDSA remains the supported
distribution path until a separately planned migration is ready.

## Native-only Management

Web management, its TCP listener, authentication and browser resources have been
removed. The application does not expose a management HTTP API.

## Shared Module Registry

Cross-device module registry synchronization is opt-in. Each device writes only
its own snapshot under the user-selected module root; workspaces have separate
registry directories. Snapshots contain module metadata and source URLs, which
may themselves include private information. Do not share the registry directory
publicly. Argument overrides, credentials, runtime errors and caches are excluded.

Logical clocks order changes, per-module device version vectors identify offline
conflicts, and the device ID resolves ties. Deleted registrations have tombstones;
registry merges never delete physical source/output files. Missing iCloud files,
unsupported schemas, unsafe paths and unresolved file conflicts stop merging.
Each snapshot is limited to 4 MB and 20,000 records/tombstones. Only the current
device snapshot may be written, with NSFileCoordinator and atomic replacement.

Source health checks use HEAD, or a bounded Range GET when HEAD is unsupported.
They report reachability and cache availability without converting or publishing
modules, and respect known Retry-After deadlines.

## Script-Hub Engine Supply Chain

The default Script-Hub module URL is pinned to a specific
`Script-Hub-Org/Script-Hub` commit instead of the floating `main` branch.

When updating the embedded engine, Surge Relay:

- accepts only `https://raw.githubusercontent.com/Script-Hub-Org/Script-Hub/...`;
- rejects `main`, `master`, and `HEAD` revisions;
- rewrites script references from the module to the same pinned revision;
- records the upstream revision and per-script SHA-256 hashes;
- rejects a repeated pinned revision if previously recorded script hashes
  change.

The JavaScriptCore HTTP bridge only allows `http` and `https`, blocks loopback,
`.local`, private, link-local, multicast, and reserved addresses, and limits
bridge responses to 20 MB.

## GitHub Publishing

GitHub owner, repository, and branch values are structurally validated before
API URLs are built. Module output directories continue to use the existing
normalization rules so generated module paths stay predictable.

## macOS Permissions

The app currently keeps `NSAllowsArbitraryLoads=true` because users can add
arbitrary HTTP module sources that must still be convertible.
App Sandbox is currently disabled because Surge Relay writes to user-selected Surge/iCloud
directories and maintains compatibility with existing non-sandboxed installs.

There is no scheduled ATS or App Sandbox migration. Before either setting
changes, the project requires an explicit exception model for user-selected
plain HTTP sources, security-scoped bookmarks for module and configuration
directories, migration coverage for existing installations, and regression
tests for conversion, local/iCloud publishing, configuration migration, and
updates. The current release hardening status and migration order are tracked
in `docs/RELEASE_HARDENING.md`.
