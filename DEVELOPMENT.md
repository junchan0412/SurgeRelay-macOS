# Surge Relay Development Guide

This document records the project conventions needed to maintain this fork.
For the current version, capability summary, code metrics, optimization order, and release checklist, see the generated `DEVELOPMENT_STATUS.md`. Refresh it with `node script/generate_project_status.mjs`; do not edit it manually. Git/upstream snapshots belong in `docs/UPSTREAM_SYNC.md` so the generated file remains reproducible after commits and tag checkouts.

## Current Architecture

Current assessment, cleanup records and future acceptance criteria are in [docs/CURRENT_PROJECT_REPORT.md](docs/CURRENT_PROJECT_REPORT.md); the documentation index is [docs/README.md](docs/README.md). The original 2.0 refactor and its historical validation are archived in `docs/archive/legacy-audits-2026-10/RELAY_2_0.md`; current behavior is defined by the code and this guide.

- `ModuleUpdatePipeline` bounds concurrency to four and restores source order. `AppModel+Updates` owns admission, cancellable preparation, aggregation and persistence; `AppModel+ModuleUpdate` owns one module's refresh. Keep cancellation and generation checks before cache/model commits.
- `EmbeddedScriptHubEngine` schedules at most four bundled `SurgeRelayScriptWorker` processes. Keep the 90-second deadline, cancellation/kill cleanup, raw-file size limits and worker-only JavaScript execution. The worker target must remain embedded in Contents/Helpers and signed before the parent app during release.
- `BoundedHTTPClient` reuses URLSession connections, limits bytes before appending, and propagates cancellation. Conversion reuses bytes read by `SourceRevisionService`; the helper receives local/pasted input through `source.txt` bound to the original URL.
- `ModuleOutputFormat` is independent of source format and storage targets. Each module produces one client output; source identity is unique per output client. Preserve default Surge decoding for legacy modules, drafts and templates.
- `ClientLocalStorage` owns each client's enabled state, directory and managed manifest. New settings enable only Surge locally; legacy explicit publish switches and Surge path fields remain readable. Partition legacy mixed-client manifests by module/asset ownership before local cleanup. Route publishing, syncing, scanning and folder catalogs through the module's client root; a shared root does not grant one client cleanup rights over another.
- `WorkspaceController.migrateWorkspace` freezes active work, flushes state, migrates owned configuration plus the full cache, commits both paths to the registry and reloads the same workspace. Retire the old persistence writer after commit; ordinary workspace switching still permits late view-draft flushes. Keep unknown user files and overlapping registry/other workspace trees when cleaning the source.
- `ModuleFileStore.commitConversion` stages `Content.cache`, `OutputFormat.json` and `Assets` together and atomically replaces `Cache/Snapshots/<module-id>`. Keep cache storage format-neutral; sanitize only Surge-family content in the format-aware conversion/preview path. Legacy component/asset caches remain readable; manual overrides stay outside the snapshot. A client change archives old overrides and retires them only after new output commits. Normalize enumerated URLs before deriving relative paths on macOS (`/var` and `/private/var`).
- `ConversionToolService` owns standalone rule/script conversion and actual Script-Hub query contracts. `AppModel+ConversionTools` owns work admission, required engine preparation, cancellation and workspace retirement; results do not register modules or publish files. Native/Web tools keep drafts and ignore results from old input generations. Rule y releases commented rules; script conversion does not expose rule x/y filters.
- `ModuleVersionRecord.outputFormat` and restore bundles retain actual output format. Deduplicate history using the existing content/assets fingerprint plus direct format comparison; preserve existing content fingerprint values. Internal snapshot-format reads must not re-enter restore recovery.
- Module summaries invalidate on `moduleRevision`; `WebModuleProjectionCache` also accounts for settings. The progress endpoint builds activity only. Asset fingerprints must remain byte-compatible with existing SHA-256 values.
- `WorkspaceOverviewView`, `ActivityHistoryView`, `ModuleSidebarStatusCard` and `SettingsPage` define the new workspace. Keep list filtering/grouping off the main actor and keep editors lazy. Native preview drafts are debounced to preview-drafts.json off the main actor, retained across selection and app restarts, and flushed before ordinary app termination. Restored drafts must compare their saved-text baseline before overwriting current content.
- Web navigation supports `overview`, `activity` and module IDs. `web-state.js` owns connection timers and lifecycle; `web-preview.js` owns drafts and response generations. Hidden mobile panes must be inert.
- WebResources is a folder resource in the Xcode project, matching project.yml. `verify_web_bundle.mjs` validates references and script syntax inside built zip/pkg bundles.
- Release scripts must use Swift 6, complete concurrency checking, `-O` and no Debug dylib. Launch smoke tests use isolated UI QA data, never the user's automation/publish configuration.

## Project Shape

- Xcode project: `Surge Relay.xcodeproj`
- App target: `Surge Relay`
- Test target: `Surge RelayTests`
- Main state owner: `SurgeRelay/AppModel.swift`; automatic publish scheduling lives in `SurgeRelay/AppModel+AutomaticPublishing.swift`, credentials live in `SurgeRelay/AppModel+Credentials.swift`, diagnostics live in `SurgeRelay/AppModel+Diagnostics.swift`, GitHub connection testing lives in `SurgeRelay/AppModel+GitHubConnectivity.swift`, GitHub publish preparation/execution lives in `SurgeRelay/AppModel+GitHubPublishing.swift`, local module scanning/import orchestration lives in `SurgeRelay/AppModel+LocalModules.swift`, local `file://` source watching and change-driven sync lives in `SurgeRelay/AppModel+LocalSourceSync.swift`, module derived state lives in `SurgeRelay/AppModel+ModuleState.swift`, module output-folder menu and remote-directory refresh orchestration lives in `SurgeRelay/AppModel+ModuleOutputFolders.swift`, module mutation and ordering lives in `SurgeRelay/AppModel+Modules.swift`, per-module local output refresh, local export, legacy cleanup, and shared publish-file assembly live in `SurgeRelay/AppModel+PublishedOutput.swift`, preview/address read access lives in `SurgeRelay/AppModel+PreviewAccess.swift`, preview edit orchestration lives in `SurgeRelay/AppModel+PreviewEditing.swift`, manual publish UI orchestration lives in `SurgeRelay/AppModel+Publishing.swift`, Script-Hub engine refresh orchestration lives in `SurgeRelay/AppModel+ScriptHub.swift`, settings forwarding lives in `SurgeRelay/AppModel+Settings.swift`, module update completion orchestration lives in `SurgeRelay/AppModel+UpdateCompletion.swift`, module update loop orchestration lives in `SurgeRelay/AppModel+Updates.swift`, Web-management token/server wiring lives in `SurgeRelay/AppModel+WebManagement.swift`, and foreground work/cancellation/history helpers live in `SurgeRelay/AppModel+Work.swift`
- Persistent settings: `SurgeRelay/Models/AppSettings.swift`
- Module model: `SurgeRelay/Models/RelayModule.swift`
- Conversion path: `SurgeRelay/Services/ScriptHubClient.swift`
- Local/GitHub publishing: `SurgeRelay/AppModel+Publishing.swift`, `SurgeRelay/AppModel+GitHubPublishing.swift`, `SurgeRelay/AppModel+AutomaticPublishing.swift`, `SurgeRelay/Services/PublishCoordinator.swift`, `SurgeRelay/Services/PublishFileAssembler.swift`, `SurgeRelay/Services/ModuleFileStore.swift`, `SurgeRelay/Services/GitHubClient.swift`
- Diagnostics export: `SurgeRelay/Services/DiagnosticReportBuilder.swift`
- Module metadata parsing: `SurgeRelay/Utilities/ModuleMetadataParser.swift`

## View Boundaries

Keep `ModulesView.swift` focused on the split-view shell, search/index coordination, toolbar mounting, editor presentation, and sheet routing. The main window uses a unified toolbar; sidebar search and module actions stay in the content safe area, and split panes clip content at their own bounds. Keep the system sidebar toggle and detail controls in the window toolbar. Workspace navigation and filters scroll with the module list so batch selection and error status do not force the sidebar beyond a compact window's height.

- `ModuleSidebarSectionPlanner` owns the sidebar grouping rules for attention, local, GitHub, and uncategorized modules. `ModuleSidebarView.swift` owns the sidebar list rendering, module rows, batch-selection checkboxes, context menu entry points, empty/sidebar states, and the bottom status card. `ModuleSidebarFilterBar.swift` owns quick filters, the full filter menu, result counts, clearing, and sort selection.
- `ModuleSidebarToolbarContent.swift` owns the fixed sidebar action bar and overflow menu buttons and their enable/help rules for add, update, publish, batch publish, and local-module scanning.
- `ModuleDetailPaneView.swift` owns main-window detail selection, the detail/preview tab picker, detail toolbar settings entry, and detail-pane search binding.
- `ModuleDetailSummaryHeader.swift` owns the module detail title, icon, metadata pills, and summary metrics. `ModuleDetailView.swift` owns the detail page composition, management relation rows, sync status, module arguments, and publishing/local file sections.
- `PublishReviewView.swift` owns the frozen publish-preview and cleanup confirmation sheet.
- `DetailInfoViews.swift` owns reusable detail rows and section chrome used by module detail pages.
- Module preview panes plus override comparison belong in `ModulePreviewViews.swift`; the AppKit `NSTextView` code/highlight bridge belongs in `ModuleCodeTextView.swift`; the editor's find/replace/go-to-line state and menu command target resolution belong in `ModuleCodeEditorController.swift`; the SwiftUI find bar and the undo/redo/find button group belong in `ModuleCodeSearchBar.swift`; small reusable visual primitives stay in `Components.swift`.
- `SettingsView.swift` owns the settings window shell, tab selection, credential preloading, and QR sheet routing. General settings belong in `SettingsGeneralView.swift`; local/GitHub publishing settings and local root diagnostics belong in `SettingsPublishingView.swift`; credentials-specific token UI belongs in `SettingsCredentialsView.swift`; Web service access UI belongs in `SettingsWebManagementView.swift`; installation/update diagnostics and export live in `SettingsDiagnosticsView.swift`; reusable settings chrome and rows belong in `SettingsComponents.swift`.

## Model Boundaries

Keep cross-service models in focused files rather than reintroducing a shared catch-all model file. Conversion output and generated assets belong in `ConversionModels.swift`; shared module counts belong in `ModuleCollectionSummary.swift`; source revision snapshots belong in `SourceRevisionModels.swift`; app-wide user-facing errors belong in `RelayError.swift`; publishing value types such as `PublishFile`, `PublishReport`, and `PublishPreview` belong in `PublishModels.swift`; update history and latest GitHub publish snapshots belong in `UpdateHistoryModels.swift`; GitHub Release payloads and release-update URLs belong in `GitHubReleaseModels.swift`; publishing coordination belongs in `PublishCoordinator.swift`; update coordination belongs in `UpdateCoordinator.swift`; Web management URL/access presentation belongs in `WebManagementController.swift`; configuration-directory migration belongs in `ConfigurationManager.swift`; work/task state and update-admission rules belong in `WorkActivity.swift`; persistent settings belong in `AppSettings.swift`; module identity and source/storage relationships belong in `RelayModule.swift`; add/edit draft state belongs in `ModuleDraft.swift`; output-folder and output-path inspection helpers belong in `ModuleOutputPath.swift`; main-window module search text, content-cache keys, content-index rebuild planning, and preview-content loading decisions belong in `ModuleSearchIndex.swift`.

## Publishing Model

`AppSettings.storageMode` is retained as a legacy compatibility field. New code should use:

- `publishToLocal`
- `publishToGitHub`

Both can be enabled at the same time. Local export and GitHub publishing share `RelayModule.publishedRelativePath`, so folder handling must stay destination-neutral. When adding code that generates publish files, pass a `PublishDestination` so local self-export protection does not accidentally remove files from the GitHub publish set.

Keep these two axes separate:

- `RelayModule.storageTargets`: the nonempty set of standalone destinations (`local`, `gitHub`, or both). `storageLocation` is the legacy single-target projection; assigning it replaces the entire target set. Web editors must submit the complete `storageTargets`.
- `RelayModule.initialSource`: whether converted content contains a valid Script-Hub `#SUBSCRIBED originalURL` (subscribed), whether the module is updated from an HTTP/HTTPS remote address without that marker (remote), or whether a local file has no subscription metadata (self-authored).

Resolve `#SUBSCRIBED` metadata from converted content, never from a user override. When it is present and valid, classify the module as subscribed and use `originalURL` for updates. When it is absent, classify an HTTP/HTTPS source as a remote source and only classify a local file as self-authored; do not label a remote update address as self-authored. A local file can restore a remote `originalURL` while still being managed as a local module. For local modules, preserve `localStorageRelativePath` whenever it is known. For a `file://` source, this is the source location and may differ from an explicitly chosen output path; preserve that choice across restarts. For a remote/subscribed local module it is the physical output location.

Treat local physical module metadata as authoritative for initial-source discovery and repair. Once a valid `#SUBSCRIBED originalURL` has been discovered, a later upstream/cache payload without that marker must not erase it: native upstream modules commonly omit the Script-Hub wrapper comment. Clear persisted subscription metadata when the user changes the registered source or conversion target. When `localStorageRelativePath` conflicts with a persisted GitHub storage value, the local path wins; when the exact path is missing, metadata recovery may uniquely match a sibling of the same extension after normalizing spaces and hyphens, then persist the real relative path. Scan `.sgmodule/.module`, `.plugin/.lpx`, `.conf` and subscribed `.stoverride` without downloading or publishing during import.

Every registered module is an independent output; legacy `publishesStandalone` and aggregate membership flags are ignored when decoding and are no longer encoded. Sidebar groups and relationship labels must respect `storageTargets` (local, GitHub, or both) and must not reintroduce a derived “remote module” category.

Manual GitHub publishing has two paths:

- publish all current outputs, with stale managed file deletion preview and confirmation
- publish selected standalone modules to their configured targets, with no stale deletion and with generated assets included. Persist each target result in selected-publish.json; retries execute only unfinished targets, validate target identity, and use current module content. Local history must not be projected as GitHub publish history.

All publishable module selection should flow through `PublishPlan` / `PublishCoordinator`. Do not recalculate publishable IDs ad hoc in UI, Web API, or `AppModel`: the same plan owns independent modules, generated asset IDs, scope labels, and the "nothing to publish" decision.

Automatic GitHub publish readiness belongs in `AutomaticPublishPlanner`. Keep the settings/token/standalone-module/cache-output admission checks there so update completion, delayed scheduling, and scheduled execution do not drift into different skip rules. `AppModel+AutomaticPublishing.swift` owns only queue/cancel/run orchestration; keep manual preview/publish and published-file assembly in `AppModel+Publishing.swift`.

Keep the selected publish path conservative: it should merge new paths into the known GitHub publish list but must not prune paths that belong to unselected modules.

Local publish self-overwrite checks also belong in `PublishCoordinator` with paths resolved by `LocalSourcePathResolver`. If a local source file and the standalone output resolve to the same relative path, skip that export instead of writing over the user's original module.

Published file assembly belongs in `PublishFileAssembler`: it owns materializing each module with argument overrides, applying Surge metadata, appending generated assets, and consulting the local self-overwrite check. `AppModel+PublishedOutput.swift` owns the shared call into the assembler plus per-module local output refresh, local export, and legacy cleanup orchestration. Keep `AppModel+Publishing.swift` focused on GitHub previews, commits, and persisted publish manifests.

Local published-file manifest planning belongs in `LocalPublishedFilesPlanner`. Keep the "same root only" managed-path reuse, stale local-file detection, cleanup preview construction, post-export persistence/cleanup decisions, and confirmed-cleanup managed path/settings/status planning there. When the configured local module root changes, do not carry stale paths or overwrite privileges from the previous root into the new root. Resolve root aliases consistently. Exclude registered local sources from managed/stale cleanup paths and recheck the protection at confirmation and deletion. Publish batches preflight all destinations, reject symlinks and duplicate/path-parent collisions, and revalidate paths inside file coordination. Inline ownership must match the relative path; damaged/mismatched declarations and invalid resource receipts never receive legacy manifest fallback.

Local source/root canonicalization and relative-path identity belong in `LocalSourcePathResolver`. Local import re-reads the physical file and subscription metadata, deduplicates against the current registry and batch, commits a native snapshot from those bytes, and rebuilds cache only. It must not download upstream or publish as a side effect of registration.

Full local output refresh always includes generated assets. Revalidate the root, module generation, and workspace activity after asynchronous publishing work before updating manifests or cleanup previews. If the context changes, preserve resource journals for recovery in the original root. File ownership snapshots include identity and hash and are rechecked inside coordination and before resource rename.

Local published-file markers and iCloud conflict safety checks belong in `ManagedPublishedFile`. Keep marker insertion after Surge `#!` metadata, managed-file detection, conflict-version validation, and conflict resolution there; `ModuleFileStore` should coordinate file writes/deletes and call this service instead of owning marker parsing inline.

GitHub publish result planning belongs in `GitHubPublishPlanner`. Keep repository privacy metadata update decisions, target descriptions, preview payload construction, publish preparation validation, stale-path candidates, path-plan persistence policy, selected-publish path merging, no-files error recognition, no-change/no-files status text, success messages, and update-history entry construction there. `AppModel+GitHubPublishing.swift` should own token checks, repository privacy probes, actual GitHub client calls, and persistence of the returned path plan; `AppModel+Publishing.swift` should stay focused on user-facing publish, preview, confirmation, and status orchestration.

Shared module counts should flow through `ModuleCollectionSummary`. Main window status, menu bar text, Web management state, and diagnostics should not independently reimplement enabled, standalone, failed, latest-update, or updateable counts unless they need the actual module objects.

Update failure message formatting lives in `Services/UpdateFailureFormatter.swift`. If the resolved update source returns 404/401/403/429, times out, fails DNS, or fails TLS validation, store that reason on the module and in update history; store local output failures separately in `localOutputError`, and let unrelated modules continue.

Update failure source-check and outcome decisions belong in `UpdateFailurePlanner`. Keep "should probe the resolved update source after a generic conversion failure", latest-module source selection for error text, cached-after-failure history, and per-module cached-failure history there. `AppModel` should perform only the actual `SourceRevisionService` check, cache reads, and independent output refresh, then apply the returned messages/history plans.

Update completion status and automatic-publish scheduling decisions belong in `UpdateCompletionStatusPlanner`. Keep the choice between queueing GitHub automatic publish, clearing an impossible automatic-publish schedule, showing local cleanup confirmation, and reporting a plain refreshed output there. `AppModel+UpdateCompletion.swift` should execute the returned schedule action, assign the returned status message, record per-module local output failures, and finish independent output work after the per-module update loop completes.

Diagnostic report assembly belongs in `DiagnosticReportBuilder`. AppModel should pass the current settings, module list, runtime state, and diagnostics snapshots into the builder; URL redaction and report DTO mapping should stay there so exported diagnostics never include source query strings, fragments, or embedded credentials.

Preview content reads belong in `ModulePreviewContentProvider`. Keep cache lookup, local Surge source fallback, argument materialization, and metadata application there. Preview edit state planning belongs in `ModulePreviewEditPlanner`: no-change detection, override base-hash refresh, conflict clearing, and save/restore/accept status text should stay there so AppModel only performs file writes, persistence, and output rebuilds.

Native module-editor submissions use the workspace-owned pending-module-saves.json queue. Freeze the draft at submission, persist before dismissing the editor, and drain serially after active work and startup finish. A failed submission must remove its intent from memory and replace the writer's retry snapshot. Retain execution failures for retry, preserve stable IDs for replayed additions, and require user retry or cancellation for intents recovered from historical backups. Keep direct/Web mutation admission checks intact. Workspace retirement stops the worker and preserves pending intents in the old workspace. Web activity snapshots expose the ordered queue without rebuilding module projections; retry/cancel routes use the current workspace header and reject the active item.

Module moves persist root-scoped old-path/hash retirements on the owning module. Write the new module and its assets first, then delete only unchanged, correctly marked retired files. Never use the full selected-publish stale list as a move cleanup list. Keep failed retirements for retry and protect registered source paths and other module owners. Default editor names come from source metadata, including local sources and unwrapped subscriptions; preserve manual edits and await lookup on immediate submission.

Module output naming belongs in `ModuleNamingPlanner`. Keep output-file uniqueness checks, detected source-format inference, local storage relative-path derivation, and loaded-module naming normalization there. AppModel should pass the current modules and settings into the planner instead of reimplementing path rules inline.

Surge module sanitizing belongs in `SurgeModuleSanitizer.swift`: keep line-ending normalization, empty Body Rewrite removal, converted Loon Map Local script extraction, and generated Script section insertion there. `ModuleProcessingWorker.swift` provides background parameter materialization, metadata application, and per-module content fingerprints. No module merge is performed.

Module source and storage enums belong in `ModuleSourceModels.swift`: keep source identity canonicalization, source format detection, storage-location display metadata, source-origin titles, and update-state titles there. `RelayModule.swift` should stay focused on persisted module fields, decoding migration, subscription metadata application, and derived published paths.

GitHub REST request plumbing belongs in `GitHubRESTClient.swift`: keep API URL construction, GitHub headers, repository visibility checks, JSON request/response handling, and contents SHA lookups there. `GitHubClient.swift` should focus on publish validation, remote tree snapshots, diffing desired files against GitHub, commit/tree/ref writes, and retrying reference conflicts.

Web management HTTP primitives belong in `WebManagementHTTP.swift`; API authentication, same-origin validation, and session cookie rules belong in `WebRequestSecurity.swift`; request authentication throttling belongs in `WebAuthenticationThrottle.swift`; connection lifecycle and event streaming stay in `WebManagementServer.swift`. Cover request parsing, API error payloads, response hardening, and event-stream headers in `WebManagementHTTPTests.swift`; cover session cookies, same-origin checks, remote access, bearer tokens, and throttling in `WebRequestSecurityTests.swift`; keep `WebManagementTests.swift` focused on runtime state, display URLs, default settings, CSP, and icon content-type behavior.

Cached module metadata refresh and update-result module state planning belong in `ModuleMetadataRefreshPlanner`. Keep restored Script-Hub subscription metadata, unchanged-source cache reuse state, source revision writeback, conversion-engine revision decisions, override base-hash/conflict decisions, preferred icon selection, icon-cache refresh decisions, detected source-format updates, content-change detection, and success/unchanged history text there. AppModel should read cached files or conversion outputs and then apply the returned module/icon plan.

Module refresh eligibility belongs in `ModuleRefreshPlanner`. Keep valid-source eligibility, updateable module filtering, and launch-time refresh decisions there so AppModel, previews, publish planning, summary counts, and startup refresh behavior stay aligned. Cover those rules in `ModuleRefreshPlannerTests.swift` instead of growing `ModelAndCoordinatorTests.swift`.

Add/edit draft planning belongs in `ModuleDraftPlanner`. Keep draft validation, duplicate effective-source checks, add-module construction, edit change detection, source revision state clearing, custom-icon planning, and local storage relative-path decisions there. `AppModel` should apply the returned add/update plan, then handle persistence, icon cache side effects, and update scheduling.

Module argument override planning belongs in `ModuleArgumentPlanner`. Keep override trimming, "default value clears storage", no-op detection, reset planning, and user-visible parameter status text there. AppModel should only apply the returned overrides, persist modules, and trigger output rebuilds.

Module output-folder catalogs belong in `ModuleOutputFolderCatalog`. Keep the merged folder menu, create-folder setting changes, local destination path planning, and GitHub directory refresh cache decisions there. `AppModel` should do the actual local directory creation and GitHub directory fetch, then apply the returned state.

Local module import planning belongs in `LocalModuleImportPlanner`. Keep scanned-candidate validation, output filename de-duplication, imported `RelayModule` construction, successful-import metadata/state writeback, and scan/import status text there. `AppModel` should only execute conversion, cache writes, persistence, and apply user-visible status/error values returned by planner helpers.

User-visible publish addresses belong in `PublishedAddressResolver`. Keep GitHub publication gating, per-module URL eligibility and generation there. `AppSettings` should remain configuration data, while AppModel, views, Web management, and diagnostics consume resolved addresses through AppModel forwarding properties.

Credential loading and token migration belong in `CredentialTokenCoordinator`. Keep GitHub Token legacy-settings migration, local-encrypted-storage-unavailable fallback, Web management access-token generation, and memory-only degradation there. `AppModel` should apply the returned token, storage status, status message, and persistence side effects rather than duplicating credential storage decision branches inline.

Credential storage belongs in `LocalCredentialStore`. Keep AES-256-GCM encryption, the configuration-directory key/data file layout, account read/write/delete, and the temporary diagnostic probe there. Do not reintroduce `KeychainStore`, `SecItem`, or any system-keychain entitlement dependency; unsigned and ad-hoc builds must keep the same save/load behavior. The credential file must never be written to iCloud-synced user settings.

Local `file://` module source watching belongs in `LocalSourceWatcher` and `LocalSourceSyncPlanner`. Keep the FSEvents stream lifecycle in the watcher, and keep watched-directory derivation, file-source selection, content hashing, changed-module detection, and user-visible sync status in the planner. Only modules whose resolved update source is a local file are watched: a local module carrying Script-Hub `#SUBSCRIBED` metadata updates from its remote `originalURL`, so its changes belong to the source revision check instead.

`LocalSourceWatcher`'s FSEvents callback must stay a file-scope function, not a closure inside the `@MainActor` class: a closure inherits the method's actor isolation, Swift 6 inserts an executor assertion, and the callback runs on a background dispatch queue, so the assertion traps with SIGTRAP on the first file event. Its `Unmanaged` bridge object must also stay a file-scope type for the same reason. Watched paths go through `realpath` because FSEvents only observes literal paths — a path reached through a symlink registers successfully and then never reports anything; do not switch to `URL.resolvingSymlinksInPath()`, which folds `/private/tmp` back to `/tmp` on macOS.

The change decision must stay the sha256 of the source file, matching `SourceRevisionService`, so repeated scans are idempotent — a successful conversion writes the same hash back to `sourceContentHash`. `AppModel+LocalSourceSync.swift` owns only watcher lifecycle, event debouncing, and calling `updateAll(only:refreshesScriptHubEngine:)`; it passes `refreshesScriptHubEngine: false` so a local file save does not also probe the upstream Script-Hub engine. FSEvents is created with `kFSEventStreamCreateFlagIgnoreSelf` so Surge Relay's own published output does not feed back as a source change. App launch also runs one scan because changes made while the app was closed produce no FSEvents notification.

Code editor text behavior belongs in `CodeSearchEngine` and `CodeEditorTextTransform`. Keep literal/regular-expression matching, wrap-around next/previous selection, single and whole-document replacement, and match summary text in the search engine; keep indent, unindent, indentation-preserving newline, comment toggling, and line lookup in the transform. Both work on UTF-16 offsets so selections stay correct in modules containing Chinese text.

Every programmatic edit must go through `CodeTextView.applyEdit(_:)`, which brackets the change with `shouldChangeText(in:replacementString:)` and `didChangeText()`. Editing `textStorage` directly leaves the change out of the undo stack, which is what previously made ⌘Z ignore indent, comment, and replace operations. The editor owns its own `UndoManager` through `undoManager(for:)`, so `Edit ▸ 撤销` routes through `ModuleCodeEditorCommands` to the focused editor and falls back to the responder chain for ordinary text fields.

Find highlighting uses `NSLayoutManager` temporary attributes rather than `textStorage` attributes, so the syntax-highlight pass cannot erase it and module content is never modified. The editor deliberately stays outside `NSScrollView` (see the note in `ModuleCodeTextView.swift`), so the system find bar cannot be used and `ModuleCodeSearchBar` provides find/replace instead; keep `usesFindPanel` off so no dead system Find path remains.

## Existing Module Safety

Do not overwrite or delete user-owned modules unless the file is known to be managed by Surge Relay.

Local publishing uses managed markers in `ModuleFileStore`. If a destination file has no marker and is not part of the previous managed publish list, writing should fail instead of replacing it. Cleanup of obsolete local files must continue to go through `PublishPreview` and explicit confirmation.

The previous managed publish list is valid only for the same local module root. If the root directory changes, old paths are historical records for the old root and must not grant overwrite or cleanup permission in the new root.

For local `file://` modules, if the source file path is the same as the target relative path, local export skips that standalone file. This prevents creating or overwriting duplicates in the user's Surge root.

## Script-Hub Metadata

Converted modules may contain a semantic source line:

```text
#SUBSCRIBED http://script.hub/file/_start_/ORIGINAL_URL/_end_/OUTPUT_NAME?type=loon-plugin&target=surge-module
```

Treat this as data, not disposable commentary. `ModuleMetadataParser.scriptHubSubscription(in:)` restores:

- subscribed original URL (`#SUBSCRIBED`) and configured update URL
- source format (`qx-rewrite`, `loon-plugin`, `surge-module`)
- output name
- Script-Hub query options
- category when present

The local scanner must prefer this original URL over the local generated file path. `ModuleArgumentProcessor.materialize` must preserve ordinary comments so `#SUBSCRIBED` and user explanations survive standalone publish output.

Web management Script-Hub advanced option defaults and group schema live in `WebResources/web-options.js`. Keep option keys, default values, and editor groups there; `app.js` should consume the exported schema instead of defining static option metadata inline.

Web management formatting helpers live in `WebResources/web-format.js`. Keep HTML escaping, attribute escaping, date/time formatting, and module preview syntax highlighting there so `app.js` stays focused on API calls, state changes, event handling, and DOM composition.

Web management list, activity, and pure editor rules live in `WebResources/web-logic.js`. Keep module list signatures, sidebar snapshot signatures, detail metadata row presence checks, search text, state titles, sidebar subtitles, failure summaries, failure-filter state, filtered sidebar modules, empty-state text, activity status/button/progress presentation, folder titles, native Surge source detection, icon URL validation, editor payload construction, draft output path previews, and output path collision notices there so live updates, sidebar rendering, detail status rows, editor saving, editor previews, and the update activity card share the same tested rules.

Web management markup helpers live in `WebResources/web-markup.js`. Keep reusable HTML fragments such as sidebar module rows, empty states, detail rows, copyable URL/value sections, preview shells, total-module and single-module detail sections, detail toolbars, argument sections and controls, advanced option containers and rows, output-folder option lists, latest-publish sections, and publish-file lists there; `app.js` should compose those fragments with live state instead of owning their escaping details.

Web management sidebar rendering lives in `WebResources/web-sidebar.js`. Keep failure-filter state application, summary-row updates, module-list rendering, and sidebar live patching there; `app.js` should route state changes to the sidebar controller instead of owning list DOM details.

Web management activity rendering lives in `WebResources/web-activity.js`. Keep update status text, refresh-button admission state, cancel button state, progress bar state, and latest-update text there; `app.js` should route state changes to the activity controller instead of owning activity DOM details.

Web management API/session helpers live in `WebResources/web-api.js`. Keep URL token extraction, session bootstrap, request headers, JSON body handling, same-origin credentials, error payload parsing, and 401 token retry there; `app.js` should call the client instead of directly owning fetch/session details.

Web management state/navigation helpers live in `WebResources/web-state.js`. Keep initial module selection, mobile history URLs, history entry construction, mobile back/popstate decisions, fallback selection, and EventSource reconnect/polling behavior there; `app.js` should coordinate rendering through those helpers instead of duplicating route or live-state subscription logic.

Web management editor UI helpers live in `WebResources/web-editor.js`. Keep module editor DOM state, add/edit form population, save-field collection, advanced option disclosure animation, Script-Hub option collection/backfill, output folder menu hydration, output path preview binding, native Surge source visibility, icon URL preview rendering, and remote source name auto-fill scheduling there; `app.js` should wire events and API calls instead of owning those editor details.

Web management feedback helpers live in `WebResources/web-feedback.js`. Keep dialog open/close animation, confirmation resolution, toast state, clipboard fallback, copy-success button state, and scroll reset there; `app.js` should call the controller instead of owning generic feedback UI state.

Web management preview helpers live in `WebResources/web-preview.js`. Keep per-module preview loading, editable preview dirty state, save/restore preview actions, and preview action error reporting there; `app.js` should only select the right preview route and react to detail toolbar events.

Swift Web management DTOs, request mutations, and API errors live in `Services/WebManagementModels.swift`. State payload construction lives in `Services/WebManagementStateBuilder.swift`. Keep `WebManagementAPI.swift` focused on HTTP route dispatch and calls into `AppModel`.

Swift Web management static asset responses, content security policy, cached icon responses, and image content-type detection live in `Services/WebManagementAssets.swift`. Do not add bundle resource lookup or image sniffing back to `WebManagementAPI.swift`.

Diagnostic payloads and snapshots live in focused files under `Models/`: report payloads in `DiagnosticReportModels.swift`, installation and crash diagnostics in `InstallationDiagnosticSnapshot.swift`, local credential diagnostics in `CredentialDiagnostics.swift`, and local-root diagnostics in `LocalModuleRootDiagnosticSnapshot.swift`. Keep diagnostic model changes there instead of adding another shared catch-all model file.

GitHub Release metadata, install guidance, checksum validation state, and version comparison live in `Models/GitHubReleaseModels.swift`. The GitHub latest-release API call and sha256 sidecar downloads live in `Services/GitHubReleaseClient.swift`; `Views/CheckForUpdatesView.swift` should remain UI-only apart from SwiftUI presentation adapters.

GitHub publish networking lives in `Services/GitHubClient.swift`. Keep API request/response DTOs in `Services/GitHubAPIModels.swift`, and keep repository path normalization, output-folder discovery, duplicate-path validation, and commit-message construction in `Services/GitHubRepositoryPath.swift` so GitHub directory-root behavior stays testable without a network client.

Module editor presentation primitives live in `Views/ModuleEditorComponents.swift`. Keep the preview card, section chrome, editor rows, output path row, output-folder picker, storage-location picker, and draft icon preview there. Composed editor form sections live in `Views/ModuleEditorSections.swift`; keep the basic information, icon, publishing, source, and conversion sections there. `Services/ModuleEditorSourceNameLookup.swift` owns remote source name auto-fill fetching and parsing; `Views/ModuleEditorView.swift` should own draft state, derived editor hints, source auto-fill debounce/write-back, folder creation, and save/cancel flow.

## Build And Test

日常 Debug 构建与启动统一使用：

```bash
./script/build_and_run.sh
```

脚本支持 `--debug`、`--logs`、`--telemetry` 和 `--verify`。Codex Run action 由 `.codex/environments/environment.toml` 指向该脚本。需要隔离配置做界面检查时使用：

```bash
SURGE_RELAY_RUN_UI_QA=1 ./script/build_and_run.sh --verify
```

UI QA 模式使用临时配置与本地模块目录，并暂停启动期和编辑后的自动更新。UI tests 使用 `/private/tmp/SurgeRelayUIQA/` 下的独立目录，runner 的测试专用 entitlement 仅允许写入这个目录，避免被测应用无法读取 runner 私有容器内的数据。测试按 runner 同级路径启动新构建产物并核对实际 bundle 路径。

PR 与 `main` push 由 `.github/workflows/qa.yml` 的 `Swift and Web regression` 检查执行 release preflight（含 Web 和自动状态页）、隔离 fixture 与 Swift 单元回归。分支保护可将该检查设为 required status check。单元回归使用临时 QA 配置、Release 与 ad-hoc 签名，保留日志、xcresult、执行数和跳过原因，无需发布私钥。本地执行同一入口：

```bash
./script/run_swift_qa.sh
```

默认结果目录为已忽略的 `build/qa-swift/run.*`，CI artifact 保留 14 天。

原生设置、模块编辑与详情 smoke test 使用独立 scheme，避免系统 UI automation 权限影响日常单元测试：

```bash
DEVELOPER_DIR="$(xcode-select -p)" \
xcodebuild test \
  -project "Surge Relay.xcodeproj" \
  -scheme "Surge Relay UI Tests" \
  -destination "platform=macOS,arch=arm64" \
  -skipPackagePluginValidation
```

该命令需要当前 macOS 桌面会话允许 Xcode UI automation；无此权限时 runner 会在执行测试代码前报告无法启用 automation mode。Web 管理界面的启动、搜索、筛选、详情与编辑交互继续由 `node script/test_web_dom_resources.mjs` 覆盖。

`ModelAndCoordinatorTests.swift` owns pure model/coordinator coverage, including source metadata restoration, source identity, published address resolution, and summary counts. `UpdateFailureTests.swift` owns update failure formatting and original-source probe planning. `DiagnosticReportTests.swift` owns diagnostic report snapshots and secret redaction. `ModulePreviewContentProviderTests.swift` owns preview content recovery and cache-miss behavior. `ModulePreviewEditPlannerTests.swift` owns preview edit save/restore/conflict state planning. `CredentialTokenCoordinatorTests.swift` owns GitHub/Web token migration, storage fallback, and generated token behavior. `WorkActivityTests.swift` owns task activity state and update-admission rules.

`ModulePlanningTests.swift` owns module naming, module editor source-name lookup, module argument override planning, sidebar section planning, output path inspection, and local self-export protection. `ModuleDraftPlannerTests.swift` owns module draft validation plus add/update planning. `ModuleOutputFolderTests.swift` owns output-folder path helpers, folder option catalogs, folder creation plans, and remote-folder refresh cache decisions. `LocalModuleImportPlannerTests.swift` owns local import candidate planning, deduplication, failure details, and user-visible scan/import statuses. `ModuleSearchIndexTests.swift` owns main-window search text, content-cache keys, and preview-content loading decisions. `ModuleMetadataParserTests.swift` owns Surge metadata parsing and metadata application rules. `ModuleMetadataRefreshPlannerTests.swift` owns cached metadata refresh planning, including restored subscription metadata, icon preference, and override base-hash rules.

`PublishPlannerTests.swift` owns publish-plan selection and GitHub publish result planning. `PublishFileAssemblerTests.swift` owns publish-file assembly. `LocalPublishedFilesPlannerTests.swift` owns local published-file manifest and confirmed-cleanup state planning. `AutomaticPublishPlannerTests.swift` owns automatic publish admission, queueing, skip messages, and cached standalone-output checks; automatic publishing needs any cached standalone output, not every standalone output. `UpdateCompletionStatusPlannerTests.swift` owns update-completion status text and scheduling decisions. `ConfigurationMigrationTests.swift` owns local configuration migration and migrated-file cleanup. `LocalPublishedExportTests.swift` owns local publish write/cleanup safety and generated asset file coverage. `LegacyOutputCleanupPlannerTests.swift` owns old output cleanup path planning. `LocalModuleScannerTests.swift` owns local module scanning, folder discovery, root diagnostics, and skipped-file reporting. `LocalSourceSyncPlannerTests.swift` owns local `file://` source selection, watched-directory derivation, content hashing, changed-module detection, and sync status text. `CodeSearchEngineTests.swift` owns editor find/replace matching, wrap-around navigation, and match summaries. `CodeEditorTextTransformTests.swift` owns editor indent, unindent, newline, comment toggling, and line lookup.

`AppSettingsTests.swift` owns settings decoding, migration defaults, and migration from removed aggregate settings. `SecurityDiagnosticsTests.swift` owns local credential round trips, credential diagnostics, local credential probe snapshots, and installation diagnostics. `SourceRevisionServiceTests.swift` owns source revision network checks and resolved update-source selection. `ScriptHubTests.swift` owns Script-Hub conversion URLs, upstream pinning and script hashes, embedded-engine bridge safety, native Surge conversion, argument materialization, advanced option summaries, and sanitizer behavior. `WebManagementTests.swift` owns Web management request parsing, API payload, session cookie, same-origin, throttling, response hardening, and icon content-type coverage. `WebManagementStateBuilderTests.swift` owns Web management state payload field mapping, independent module projections, and activity progress rules. `GitHubReleaseTests.swift` owns GitHub settings, remote directory discovery, release asset parsing, checksum validation, and install guidance coverage. `GitHubPublishTests.swift` owns GitHub publish diffing, preview, duplicate path rejection, commit snapshots, and reference-move retry coverage; GitHub network fakes belong in `GitHubTestSupport.swift`. Keep shrinking the larger test files by moving similarly cohesive tests into focused files instead of adding more unrelated cases there.

Use the local Xcode beta explicitly:

```bash
node --check SurgeRelay/WebResources/web-logic.js
node --check SurgeRelay/WebResources/web-options.js
node --check SurgeRelay/WebResources/web-format.js
node --check SurgeRelay/WebResources/web-markup.js
node --check SurgeRelay/WebResources/web-sidebar.js
node --check SurgeRelay/WebResources/web-activity.js
node --check SurgeRelay/WebResources/web-api.js
node --check SurgeRelay/WebResources/web-state.js
node --check SurgeRelay/WebResources/web-editor.js
node --check SurgeRelay/WebResources/web-feedback.js
node --check SurgeRelay/WebResources/web-preview.js
node --check SurgeRelay/WebResources/app.js
node script/test_web_resources.mjs
node script/test_web_dom_resources.mjs
./script/check_release_configuration.sh
```

`Surge Relay.xcodeproj/project.pbxproj` is maintained alongside `project.yml`. When adding a Swift source file, also add its file reference/build file entries to the Xcode project, or regenerate the project with the project's preferred tooling; `script/check_release_configuration.sh` fails the release preflight if any Swift file under `SurgeRelay/`, `SurgeRelayTests/`, or `SurgeRelayUITests/` is missing from the project.

```bash
DEVELOPER_DIR="$(xcode-select -p)" \
xcodebuild test \
  -project "Surge Relay.xcodeproj" \
  -scheme "Surge Relay" \
  -destination "platform=macOS"
```

The active maintenance machine may print CoreSimulator version warnings even for macOS builds. Treat them as environmental warnings unless the command exits non-zero.

## Performance Notes

`ModuleCodeEditorController` performs find and replace computation off the main actor, including explicit keyboard commands. Keep request generations and text revisions around asynchronous results so queries, reloaded content, and new edits cannot receive stale highlights or replacements. Regular-expression enumeration must remain cancellable. `CodeSearchEngine.maximumMatchCount` limits highlights only, never the scope of replace-all.

`CodeTextView` renders the gutter bitmap for the viewport reported by SwiftUI scroll geometry through its controller; direct AppKit containers fall back to clip-view bounds. Do not allocate a bitmap as tall as the document. SwiftUI alone controls the live text view frame: measure wrapping using the isolated TextKit size cache, because changing the live frame during sizeThatFits creates layout and forced-scroll loops. Invalidate the shared UTF-16 line index on content mutation or reload, not by Swift String equality: canonically equivalent strings can have different UTF-16 offsets. `ModuleCodeEditorControllerTests` covers asynchronous commands, draft protection, Unicode cursor positions, stable size measurement, and the viewport allocation bound.

Per-module output refresh reports success explicitly and persists localOutputError independently of source/cache state. A failing module must never stop subsequent modules, and editing one module must not read or publish unrelated caches. Selected local publishing must derive managed paths through `LocalPublishedFilesPlanner` to avoid carrying overwrite permission across local roots. Read the converted source before deleting a preview override during restoration.

Local output adoption requires a frozen diff, unchanged output and file hash, source-path protection, and an original-file backup before adding or rebinding management markers. Automatic rebinding additionally requires a known path in the same root, matching filename and subscription source, and no other registered module/source owning the old path. Mismatched but valid markers retain a manual review route; malformed markers and unresolved iCloud conflict versions remain blocked. Missing-file recovery publishes only that module to the local target. Folder discovery excludes the active configuration/cache trees and validates stored folder candidates against files, packages, and symbolic links before presenting them.

The module list should not eagerly read every converted preview at launch. `ModulesView` keeps metadata-only search available immediately and builds the heavier converted-content search index only after the user enters a search query. Preserve that lazy behavior when changing search or preview code. Small previews (up to 8 KiB each) share a 256 KiB UTF-8 budget. Other entries retain only a match or miss for the normalized query and preview revision. The sidebar refresh key must include the result query because two queries can have identical module revisions and different matches.

### Native memory regression

Run `python3 -B script/measure_native_memory.py trial --runs 5` from the project root with a fresh result name. The script copies tracked source paths from the working tree into `build/memory/trial`, inserts a driver only into that copy, and builds Release for the current Mac. Each run uses a temporary QA workspace with 100 local modules up to 5 MiB. The driver refreshes metadata, runs the sidebar search loop, verifies 100 hits, holds the index, previews the largest module and updates eight local modules. Confirm the preview digest matches the baseline. The driver bypasses window interaction and automatic services. For startup alone, pass `--app "/path/to/Surge Relay.app"` and optionally `--count 1000` or `--count 5000`.

Each JSON summary row lists mean and sampled peak physical footprint, mean and sampled peak RSS, cumulative kernel peak physical footprint (all in MiB), then elapsed seconds. Sampling targets 20 ms and covers the app process only. Compare medians on the same host and keep initial idle and post-update idle separate.

### Icon and editor loading

`ModuleIconView` must not synchronously read and decode cached icon files from `body`; icon data is loaded on a utility task keyed by module/icon revision. Keep disk I/O out of SwiftUI redraw paths.

`ModuleDetailPaneView` mounts a preview editor only after the user first selects the preview tab. Do not eagerly create hidden code editors for every selected module: doing so consumes memory and can surface cache-miss errors while the detail tab is visible.

Web management list updates use `sidebarListSignature(snapshot)` from `WebResources/web-logic.js` to decide whether a sidebar re-render is needed. When adding fields that affect list rows, search subtitles, icons, relationship labels, or failure state, update that signature path in one place and run `node script/test_web_resources.mjs`. Detail metadata rows use `metadataRowPresenceChanged(previous, next)` from the same file to decide when patching is not enough and a full detail render is required.

`script/test_web_dom_resources.mjs` provides a dependency-free DOM harness for the Web management shell. Keep it focused on behavior that depends on the real `index.html` structure and `app.js` startup path: required nodes, initial state rendering, detail sections, update admission controls, and editor output-path preview behavior.

## Release

Minimum supported OS is macOS 15.0 for the app, helper and both test targets. Keep project.yml and the checked-in Xcode project synchronized. The appcast generator derives minimumSystemVersion from MACOSX_DEPLOYMENT_TARGET; do not rewrite older appcast entries, whose binaries still require their original OS. Release verification checks LSMinimumSystemVersion, every architecture of every bundled Mach-O and the generated icns icon. A target-15 build and tests on a newer host establish build compatibility; report macOS 15 runtime coverage separately.

Release builds require:

- Sparkle EdDSA private key in the keychain
- stable self-signed signing identity: `Surge Relay Self-Signed Code Signing`
- unchanged bundle identifier: `com.allenmiao.SurgeRelay`

Before importing signing certificates or calling GitHub, run the local release preflight:

```bash
VERSION=X.Y.Z BUILD=N ./script/check_release_configuration.sh
```

The preflight checks version/build consistency, Sparkle feed and public key metadata, Web resource syntax and behavior/DOM tests, the latest appcast entry, the release entitlement, shell syntax for release scripts, and the GitHub Actions release entrypoint.

Build release assets with:

```bash
REQUIRE_SPARKLE_SIGNATURES=1 \
REQUIRE_STABLE_CODESIGN=1 \
VERIFY_APPCAST=1 \
UPDATE_APPCAST=1 \
DEVELOPER_DIR="$(xcode-select -p)" \
./script/build_release_assets.sh
```

After creating a GitHub Release, verify remote assets:

```bash
REQUIRE_SPARKLE_SIGNATURES=1 \
EXPECT_ADHOC_SIGNATURE=0 \
EXPECTED_CODESIGN_AUTHORITY="Surge Relay Self-Signed Code Signing" \
./script/verify_github_release_assets.sh \
  --repo junchan0412/SurgeRelay-macOS \
  --tag vX.Y.Z
```

## Documentation Checklist

When changing behavior, update:

- `README.md` for user-facing behavior
- `CHANGELOG.md` for release notes
- `DEVELOPMENT.md` when architecture, release, or safety invariants change
- the source documentation used by `script/generate_project_status.mjs`, then run the generator when completing a broad optimization pass

Verify that the generated status page is current with:

```bash
node script/generate_project_status.mjs --check
```

## Upstream Sync

本 fork 相对 `EEliberto/SurgeRelay-macOS` 的分叉审查、可移植清单与同步流程见 [`docs/UPSTREAM_SYNC.md`](./docs/UPSTREAM_SYNC.md)。默认不要无过滤 merge upstream；按主题挑选补丁并更新该文档。
