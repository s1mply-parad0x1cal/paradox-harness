# Changelog

All notable changes to `paradox-harness` (`pdxh`) are documented in this file.

## [Unreleased]

### Changed
- Source builds and CI use [Blood 0.0.29](https://github.com/anomalyco/blood/releases/tag/v0.0.29)
  and its first-party packages at `e81cbcb`. Run `./scripts/bootstrap-toolchain.sh`
  and `blood pkg fetch` with the checkout's compiler on your `PATH`.

## [v1.1.1]

### Added
- Optional [final answer validation](docs/reference.md#final-answer-validation)
  for single-turn automation. `--require-output` checks the full answer against a
  bounded format or literal. On mismatch, the CLI withholds the answer and exits
  6 without a repair request. Receipt checks and answer-only recovery still apply.

### Changed
- Source builds, packages and CI now use [Blood 0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28).
  Bootstrap the pinned compiler and run `blood pkg fetch` to refresh dependencies.
  Root grants identify their source. SQLite connections use the host randomness
  provider, with deterministic seeds for simulated tests and offline replay.
- The terminal package now distinguishes Ctrl+J from Enter directly.

## [v1.1.0]

### Added
- `pdxh attest-pr` generates and verifies offline change manifests from Git, committed
  workspace edits and a fresh successful check. See the [CLI reference](docs/reference.md#offline-change-attestation)
  for privacy limits and the [contribution guide](CONTRIBUTING.md#self-hosted-commits)
  for the single-commit workflow and post-squash checks.
- Configuration and trust model checks now run alongside filesystem tests and offline
  fixtures for streaming, compaction and structured events.

### Changed
- Attestations now use `pdxh.attest.v2` and require operator-selected exact
  successful shell checks after the final mutation. Historical v1 manifests
  remain available for integrity review and cannot satisfy the provenance gate.
- Automatic verification requires typed receipt expectations. Interactive model
  verdicts remain advisory and cannot satisfy attestation requirements.
- Tool calls use typed arguments and shared authorization rules. Restoring or forking
  an existing v1.0 session preserves its original tool schemas.
- Blood modules use one namespace per file. Native tests synchronize on events.
- PR builds check contributor eligibility before checkout. CI verifies provenance
  on the PR and again on the resulting commits on `main`.

### Fixed
- Reasoning-only streams no longer complete with an empty answer. In default mode,
  the harness can use one remaining round for an answer without executing more tools.
- A tool request on an answer-only retry now reports
  `tool call rejected during answer-only recovery`. Headless and JSON runs
  retain exit 5. The harness rejects the call before dispatch.
- Automatic receipt verification checks the current operator task. Ambiguous tasks
  after steering require an explicit verification request.

### Qualification guidance
- Documented [model pairing recommendations](docs/reference.md#release-qualification-guidance)
  for general use, supervised work with explicit checks and profiles withheld
  from qualification. The policy reflects limited live samples on the prior
  candidate. It leaves model selection and approval gates unchanged.

### Upgrade notes
- Existing ledgers remain usable. Run a new successful check after the last edit before
  attesting older work. Earlier receipts lack the required mutation sequence.
- Use a standalone Git checkout for Git-backed attestation. Absolute export paths
  require a caller-owned directory with mode `0700`.

## [v1.0.0] — 2026-12-29 (Public 1.0 Stabilization Release — Blood 0.0.26)

### Added
- **Multi-Runtime Context Discovery & SSE Telemetry (`src/engine/catalog.blood`, `src/engine/telemetry.blood`, `src/engine/stream_split.blood`):**
  - Added `llama-server` `/props` and `llama-swap` `/upstream/<model>/props` `default_generation_settings.n_ctx` active-slot discovery, taking precedence over static `/v1/models` `meta.n_ctx_train` metadata (`1..262144` clamp).
  - Added `delta.reasoning` stream splitting alongside `delta.reasoning_content` and inline `<think>` tags so reasoning traces remain isolated from `response.answer` and Zone 1 assistant history across `paradox-engine`, `llama-server`, `llama-swap`, `Strata`, and `vLLM`.
  - Added bounded SSE KV-cache and reasoning token fallbacks (`prompt_tokens_details.cached_tokens` -> `usage.cached_tokens` -> `timings.cache_n`; `completion_tokens_details.reasoning_tokens` -> `usage.reasoning_tokens`), rejecting counts exceeding `prompt_tokens` or `completion_tokens`.
- **Binary-Adjacent System Prompt Discovery (`src/workspace/config.blood`, `src/ffi/posix.blood`):**
  - Resolved `/proc/self/exe` via `readlinkat` to append `<prefix>/share/pdxh/templates/prompts` as a deduplicated lowest-precedence system fallback below `$XDG_DATA_DIRS` and `${XDG_DATA_HOME}`, enabling custom-prefix `install.sh` deployments and clean system accounts to discover `/prompts` without `~/.local/share/pdxh`.
- **Isolated `--worktree` CLI Parity & Clean-Account CI Smoke (`src/main.blood`, `src/workspace/worktree.blood`, `scripts/ci_local.sh`, `.github/workflows/ci.yml`):**
  - Forwarded all CLI configuration overrides (`--plain`, `--json`, `--verbose-thinking`, `--verify`, `--max-turns`, `--model`, `--engine-port`, `--verifier-port`, `--verifier-model`, `--sandbox-profile`, `--sandbox-fs`, `--build-cache`, `--cache-max-mib`, `--think`, `--context-cap`) plus `PDXH_THINK` into `--worktree` child runs while propagating child exit statuses.
  - Added argument-free `/think` policy inspection in TUI/`--plain` chat and end-to-end clean-account `/prompts` smoke tests in local and GitHub Actions CI.

### Fixed
- **Ignored-`.pdxh/` `--worktree` Archiving (`src/workspace/worktree.blood`):** Moved `archive_worktree()` ahead of `git add --intent-to-add` and `git diff` so repositories with `.pdxh/` in `.gitignore` archive `.pdxh/results/<session>/changes.patch` cleanly without Git pathspec errors or duplicate `--json` `run_exit` events.
- **Read-Only `/usr` Submount Locking in Sandboxes (`src/ffi/posix.blood`):** Added `readonly_bind_usr()` in `__sandbox_init` and `__git_sandbox`, falling back on `EINVAL` (`MNT_LOCKED` child mounts under `/usr`) to `MS_BIND | MS_REC` paired with fail-closed recursive `mount_setattr` (`AT_RECURSIVE | AT_SYMLINK_NOFOLLOW`, `MOUNT_ATTR_RDONLY | MOUNT_ATTR_NOSUID | MOUNT_ATTR_NODEV`).
- **Non-`samefs` OverlayFS VFS & Cache Traversal (`src/ffi/posix.blood`):** Relied on kernel `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV)` mount confinement for regular files and non-directory build-cache entries whose OverlayFS layers report distinct `anon_bdev` `st_dev` identifiers, fixing automatic `OverlayFS -> sealed memfd` fallback on nested overlays while still rejecting file bind-mount crossings (`EXDEV`).
- **Explicit `memfd` `pdxh doctor` Probes (`src/tools/doctor.blood`):** Honored `--sandbox-fs memfd` / `PDXH_SANDBOX_FS=memfd` as `PASS` without emitting false OverlayFS fallback warnings, and classified `ENOSPC` (`errno 28`) user-namespace exhaustion alongside `EPERM`/`EACCES`.

### Changed
- Added ELF dynamic dependency auditing (`binutils` `readelf -d` `libc.so.6` + `libm.so.6` assertion) to `packaging/arch/PKGBUILD` `check()`.
- Stabilized the `v1.0.0` CLI flags, 10-key `config.toml`, additive `.pdxh/ledger.db` SQLite WAL schema, `.pdxh/approve.sock` protocol, and `--json` NDJSON event contracts on pinned **Blood `0.0.26`** (`161/161` offline native tests, `0` lint findings).

---

## [v0.9.5] — 2026-12-28 (Blood 0.0.26, Pre-v1.0.0 Ergonomics & Local CI Parity)

### Changed
- Upgraded the pinned compiler and all 23 first-party Blood packages (adding `git.config`) to
  **Blood `0.0.26`** (`#9278c48e`, `CACHE_FORMAT` 43), updating pinned SHA-256 digests in
  `scripts/bootstrap-toolchain.sh`, `scripts/check-pins-and-provenance.sh`, CI/release workflows,
  tests, visuals, and documentation.
- Added `std.sys.Env` to `open_screen` and `Dashboard` in `src/ui/console.blood` for Blood `0.0.26`
  `terminal.Host.open_options` capability requirements.
- Shipped pre-v1.0.0 performance, tool-call, context, and governance upgrades: scoped `code_search`,
  self-healing `fs_edit`, structured `scrub()`, compaction hysteresis, parent-`DirFd` sandbox walks,
  Ubuntu 24.04 Docker local CI parity (`scripts/ci_local.sh`), AI-first docs split (`docs/`), and
  Hybrid AI-only provenance gates (`scripts/check-pins-and-provenance.sh`).

### Fixed
- Guarded empty `std.path.parent()` results before calling `MemFs.make_dir_all()` in
  `src/tools/execute.blood` for Blood `0.0.26` root-path strictness.
- Restored `PRAGMA integrity_check` in `src/tools/doctor.blood` (`bsqlite` implements
  `integrity_check`, not `quick_check`).

---

## [v0.9.4] — 2026-12-27 (Blood 0.0.25)

### Changed
- Upgraded the pinned compiler and all 22 first-party Blood packages to **Blood `0.0.25`**
  (`427981f4d5a5`), picking up upstream ownership cold-check/query performance and ThinLTO fixes
  with pinned SHA-256 release digests in `scripts/bootstrap-toolchain.sh`, CI/release workflows,
  tests, visuals, and documentation.

---

## [v0.9.3] — 2026-12-26 (Blood 0.0.24 & Public Governance)

### Changed
- Upgraded the pinned compiler and all 22 first-party Blood packages to **Blood `0.0.24`**
  (`41b020de0f82`, `CACHE_FORMAT` 37), updating pinned release SHA-256 digests in
  `scripts/bootstrap-toolchain.sh`, CI/release workflows, and public visuals/docs.
- Hardened `blood --version` validation in `scripts/bootstrap-toolchain.sh`,
  `scripts/package-release.sh`, and `.github/workflows/ci.yml` to handle Blood `0.0.24`'s Stage-1
  version output format, and synced `package.blood` `version` enforcement in `package-release.sh`.
- Updated `packaging/arch/PKGBUILD` to isolate builds via `BLOOD_CACHE_DIR`, run `blood pkg fetch`
  in `prepare()`, and build offline with `blood pkg fetch --offline` in `build()`.

### Fixed
- Added `O_NONBLOCK` to `host_read_regular_bytes()` so untrusted repo FIFOs cannot hang startup.
- Made `mask_git_secrets()` in `__git_sandbox` recursive (up to depth 100, masking nested secrets
  and hard-linked files) rather than top-level only.
- Isolated malformed/non-UTF-8/symlink/oversized untrusted repo config and prompt files during
  workspace trust inspection instead of aborting startup or `pdxh trust inspect`.
- Surfaced `ConfigError` as a `[FAIL] config.toml` check in `pdxh doctor` (exit `1`) instead of
  silently falling back to defaults.
- Aligned `PDXH_BUILD_CACHE=true|false` support in `sandbox_config()` and forwarded `XDG_DATA_DIRS`
  in `--worktree` sessions.
- Removed hardcoded private model-alias `enable_thinking` special case from `src/core/loop.blood`.

### Added
- `ROADMAP.md`, two-tier `AGENTS.md` (`AGENTS.md` + `src/ffi/AGENTS.md`), expanded
  `CONTRIBUTING.md` (issue-first scope, inbound=outbound MIT + DCO v1.1 provenance attestation,
  human-accountable AI-assisted contribution policy), and `.github/PULL_REQUEST_TEMPLATE.md`.

---

## [v0.9.2] — 2026-12-25 (Blood 0.0.23)

### Changed
- Upgraded the pinned compiler and first-party packages to Blood `0.0.23`. Builds and CI now use
  an external cache. Remove checkout-local `XDG_CACHE_HOME` overrides and rerun `blood pkg fetch`.
- Routed sandboxed Blood builds through the isolated XDG cache. `pdxh cache clean` also retires
  the legacy workspace cache mount's backing directory.

### Fixed
- Unix socket tests now use descriptor-relative addresses even when temporary workspace paths
  exceed the Linux socket address limit.
- Release packaging checks the compiler pin and the complete binary version against the tag.

## [v0.9.1] — 2026-12-25 (Gate 15: Architecture & TUI Visuals, GitHub CI/Release Workflows & Arch Packaging)

### Added
- `docs/assets/architecture.svg`: Deterministic vector architecture diagram illustrating the 3-Zone
  KV-prefix pipeline & loopback SSE transport, transactional pinned VFS & SQLite WAL ledger, and
  native `__sandbox_init` namespace + BPF `seccomp` isolation.
- `docs/assets/tui-preview.svg` and `scripts/gen-tui-svg.sh`: Reproducible terminal preview SVG
  driven from offline `pdxh replay --json` and `pdxh doctor --json` receipts.
- `.github/workflows/ci.yml`: Ubuntu 24.04 CI workflow with unprivileged user-namespace enablement,
  pinned Blood `0.0.22` caching/bootstrap, check/build/native test/lint gates, and
  `package-release.sh --version ci-smoke` + `install.sh` smoke verification.
- `.github/workflows/release.yml`: Tag-triggered (`v*.*.*`) release packaging and GitHub Release
  asset upload (`pdxh-<tag>-linux-x86_64.tar.gz` + `SHA256SUMS.txt`).
- `.github/ISSUE_TEMPLATE/bug_report.yml`: Structured bug report issue form.
- `packaging/arch/PKGBUILD`: Arch Linux package definition (`depends=('glibc')`) installing
  `/usr/bin/pdxh`, `/usr/share/pdxh/templates/...`, and MIT license.
- `pdxh --version` / `-V` flag and `ci-*` version support in `scripts/package-release.sh`.

---

## [v0.9.0] — 2026-12-25 (Gate 14A + Gate 14B: Blood `0.0.22`, XDG Config & Trust Gate, Prompt Templates & `--json` Stream)

### Added (Gate 14B)
- **Strict XDG Configuration & BLAKE3 Workspace Trust Gate (`src/workspace/config.blood`):**
  - Precedence: `CLI flags` > `PDXH_* env vars` > `trusted <workspace>/.pdxh/config.toml` (or `<workspace>/pdxh.toml`) > `${XDG_CONFIG_HOME:-$HOME/.config}/pdxh/config.toml` > compiled defaults.
  - Strict TOML validation via Blood's first-party `toml` package accepting only the 9 safe keys (`default_model`, `engine_port`, `verifier_port`, `verifier_model`, `sandbox_profile`, `sandbox_fs`, `build_cache`, `cache_max_mib`, `context_cap`), failing closed with file/key diagnostics on unknown, out-of-range, or security-weakening keys.
  - `pdxh trust [status|inspect|approve|revoke]` and TUI/`--plain` `/trust` commands backed by `${XDG_DATA_HOME:-$HOME/.local/share}/pdxh/trust.toml` (dir `0700`, file `0600`) mapping canonical workspace `realpath` -> combined BLAKE3 digest of repo-local config and `.pdxh/prompts/*.md`. Any byte change invalidates trust automatically; untrusted repo config/prompts are ignored with concise notices (and `config_notice` event/field under `--json`).
- **Zero-Zone-0 Markdown Prompt Templates (`src/control/prompts.blood`, `templates/prompts/`):**
  - Discovers `*.md` templates across user XDG config, installed `${XDG_DATA_HOME:-~/.local/share}/pdxh/templates/prompts/`, and trusted `<workspace>/.pdxh/prompts/` without adding any tokens to Zone 0.
  - Built-in slash commands cannot be shadowed by template filenames (`undo.md` cannot override `/undo`).
  - `/prompts` lists discovered templates with scope and first-line summary; `/<template> [args...]` and `/prompt <template> [args...]` perform single-pass `$ARGUMENTS` and `$1`..`$9` expansion, `scrub()`, and preflight `output_budget()` validation before submitting a normal Zone 1 user turn.
  - Bundled 3 starter templates under `templates/prompts/`: `review.md`, `commit-msg.md`, and `audit.md`.
- **Structured Headless Automation (`--json` NDJSON Stream, `--max-turns` & Deterministic Exit Codes):**
  - `--json` across `run`, `read`, `headless`, `dry`, and `replay` plus `--max-turns <1..64>`, `--verbose-thinking`, and `--verify`.
  - Emits scrubbed, ANSI-free single-line NDJSON events (`config_notice`, `session_start`, `turn_start`, `thinking_summary`, `tool_call`, `tool_receipt`, `compaction`, `verifier_result`, `turn_end`, `run_exit`) on `stdout` with raw `<think>` omitted unless `--verbose-thinking` is passed.
  - Deterministic exit codes: `0` (clean/`Pass`), `1` (usage/config/lock/init), `2` (approval/permission rejected), `3` (verifier `Hold`), `4` (context budget exhausted or `--max-turns` reached), `5` (engine transport/HTTP/stream error).
- Deterministic offline native test suite `src/tools/gate14_tests.blood` (`137/137` passing, `0` `Clock.sleep`, `0` lint findings).

### Changed (Gate 14A)
- Upgraded pinned toolchain and lockfile from Blood `0.0.19` to **Blood `0.0.22`** (`CACHE_FORMAT`
  34, `b2.sig.v16`), reconciling `sql.sqlite.Memory` `std.sys.Clock` wiring and `is`-pattern cursor
  semantics across all modules and test suites.
- Standardized release builds on `BLOOD_CPU=generic` for portable Linux x86-64 binaries linking
  exclusively `libc.so.6` and `libm.so.6`.
- Refactored `scripts/smoke.sh` to take explicit CLI model IDs or `PDXH_SMOKE_MODEL` /
  `PDXH_ENGINE_PORT` with `--help` usage instead of workstation-specific default aliases.
- Overhauled `README.md` and expanded `.gitignore` to block `dist/`, `*.db*`, `*.log`, and release
  archives.

### Added
- `scripts/bootstrap-toolchain.sh`: Downloads and SHA-256-verifies pinned Blood `0.0.22` into
  `.toolchain/` and purges stale compiler caches.
- `scripts/package-release.sh`: Builds portable `BLOOD_CPU=generic` `./pdxh`, runs check/test/lint
  and `readelf -d` `libc`+`libm` assertions, and produces `dist/pdxh-<version>-linux-x86_64.tar.gz`
  plus `dist/SHA256SUMS.txt`.
- `scripts/install.sh`: Verified end-user installer and atomic in-place upgrader (`--version`,
  `--prefix`, `--data-dir`, `--from-dist`, `--uninstall`) verifying `SHA256SUMS.txt` prior to
  extraction without modifying shell RC files.
- Public repository documentation: `LICENSE` (MIT), `THIRD-PARTY-NOTICES.md`, `SECURITY.md`,
  `CONTRIBUTING.md`, and `CHANGELOG.md`.

---

## [v0.8.0] — 2026-12-25 (Gate 13: Operator Escapes, Split Verifier, Continuity & Rewind)

### Added
- Sandboxed operator shell escapes in TUI and `--plain` chat: `!!<cmd>` (inspect-only inside
  `__sandbox_init`, zero context/KV impact) and `!<cmd>` (`post_execute`-scrubbed, SQLite-receipted,
  staged onto the next Zone 1 user prompt with `[+N staged !cmd]` status badge and `/pending [clear]`).
- Split verifier worker routing via `PDXH_VERIFIER_PORT` and `PDXH_VERIFIER_MODEL` so `/verify` and
  `harness_ctl(verify_subagent)` preserve the primary model's hot KV slot and `u.prompt` budget
  anchor, with separate verifier telemetry in receipts, `/stats`, and `pdxh doctor`.
- Live in-session `/model [id|list]` switching that updates model capacity and clears stale prompt
  anchors while keeping Zone 0 byte-identical.
- CLI session continuity flags (`-c`/`--continue`, `chat -c [model]`, `-r [session_prefix]` /
  `--resume`), 64-character scrubbed/ANSI-stripped auto-titles, `/title <text>`, and atomic
  `BEGIN IMMEDIATE` additive SQLite migration for `v0.5.2`–`v0.7.0` ledgers.
- `/rewind <turn> [--note "..."]` reversing post-`<turn>` committed WAL file edits after full
  pre-flight byte verification, forking at `<turn>`, and appending a scrubbed Zone 1
  `[rewind summary from turns M..N]`.
- `./pdxh export [SESSION] [--format md|jsonl] [--out PATH]` and `/export [md|jsonl]` writing
  atomic `0600` Markdown reports or NDJSON event logs with edit diffs, BLAKE3 stamps, compaction
  and rewind markers, and telemetry (`133/133` native tests).

---

## [v0.7.0] — 2026-12-24 (Gate 12: Self-Hosting Profiles, `git_inspect`, Build Cache & `doctor`)

### Added
- Hardened read-only `git_inspect` tool (`status`, `diff`, `log`, `show`, `blame`) executing
  `/usr/bin/git` directly via `execve` inside `__git_sandbox` with secret masking, disabled
  hooks/protocols/external diffs, flag-injection guards, Tier 1 zero-disk-spill truncation, and
  `v0.6.0` snapshot restore migration.
- Host-isolated persistent `.pdxh/build-cache/{xdg,blood,target}` (`PDXH_BUILD_CACHE=on|off`,
  `PDXH_CACHE_MAX_MIB=2048` pre-launch quota check, `pdxh cache [status|clean]`, `/cache`) keeping
  `/work/.pdxh` masked `0000`.
- Read-only `/work/.toolchain` sandbox passthrough (`PDXH_MASK_TOOLCHAIN=0|1`) enabling
  self-hosted Blood checks inside `shell_exec` while keeping `.toolchain` blocked in file tools.
- `PDXH_SANDBOX_PROFILE=build|strict` resource profiles (`ovl:build`, `ovl:strict`, `memfd:build`,
  `memfd:strict`) without weakening the x86-64 BPF `seccomp` allowlist.
- `./pdxh doctor [--json] [--require-engine]` and TUI `/doctor` probing VFS syscalls, leases, locks,
  live user-namespace/OverlayFS/seccomp sandbox execution, SQLite WAL health, build-cache quota,
  local tools, and `/v1/models` (`129/129` native tests).

---

## [v0.6.0] — 2026-12-24 (Gate 11: Dynamic Context Budgeting & KV-Aware Compaction)

### Added
- Automatic `/v1/models` capacity discovery (`context_length` / `max_model_len`, up to 262,144
  tokens), `PDXH_CONTEXT_LIMIT`, `PDXH_MAX_TOKENS`, and `PDXH_CONTEXT_PRESSURE` (`warn,auto,stop`).
- Non-destructive KV-prefix-preserving Zone 1 compaction (`/compact`, `/compact preview`,
  `/context [history]`, `/budget`, `/stats`, `harness_ctl(prune_subtask)`), version 2 projection
  snapshots with BLAKE3 integrity verification, and monotonic asymmetric reduction credit
  (`124/124` native tests).

---

## [v0.5.2] & [v0.5.1] — 2026-12-24 (Security Hardening Pass)

### Fixed & Changed
- Workspace-local `.pdxh/approve.sock` protocol with mandatory `SO_PEERCRED` check, cryptographic
  nonce matching, and transient `accept` recovery; TUI confirmation type-ahead draining.
- Session-isolated scrubbed `.pdxh/scratch/` logs, PEM redaction prior to ranged reads and regex
  search, mandatory Tier 2 approval across creates/edits/overwrites, duplicate `call_id` rejection,
  WAL reconciliation on publication errors, combined dry-mode `/diff`, and `--worktree` Git filter
  refusal (`92/92` native tests).

---

## [v0.5.0] — 2026-12-23 (Gate 10: TUI Session Management)

### Added
- In-picker and slash-command session management: `/rename`, `/fork`, `/delete` (confirmation-gated
  while preserving receipts and `/undo`), and create-only `0600` `/export` (`64/64` native tests).

---

## [v0.4.0] — 2026-12-23 (Gate 9: Persistent Sessions, History & Resume)

### Added
- Atomic SQLite `chat_sessions` checkpoints preserving frozen Zone 0 prefix/schemas, skill digests,
  turn numbering, and interrupted-turn flags, plus `pdxh sessions` and `pdxh resume` (`54/54`
  native tests).

---

## [v0.3.1] & [v0.3.0] — 2026-12-23 (Gate 8: Interactive Blood TUI & Model Discovery)

### Added
- Full-screen terminal UI (`pkg/terminal` + `pkg/tui`), optionless loopback `/v1/models` picker
  remembering workspace defaults, `@` gitignore-aware fuzzy path completion, collapsible 5-line
  reasoning preview (`Ctrl+O`), live stream steering (`Ctrl+S` / `.pdxh/steer`), and dual
  keyboard + Unix socket approval (`47/47` native tests).

---

## [v0.2.0] — 2026-12-23 (Gates 6–7: Transactional Pinned VFS & Zero-Dep Kernel Sandbox)

### Added
- `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS)` pinned workspace VFS, `F_SETLEASE` read leases,
  `O_TMPFILE` + `RENAME_NOREPLACE` staged publication, exclusive `workspace.lock`, SQLite WAL
  `mutation_intents` crash recovery, verified `/undo`, zero-dependency user-namespace +
  OverlayFS/`memfd` + x86-64 BPF `seccomp` sandbox (`__sandbox_init`), and `--worktree` detached
  Git isolation (`33/33` native tests).

---

## [v0.1.0] — 2026-12-22 (Gates 1–5: Core Loop, Formal Policy Gate & Offline Replay)

### Added
- Frozen Zone 0 system prompt and tool schemas, loopback OpenAI SSE streaming client with `<think>`
  separation, `pkg/verify` model-checked Tier 0–3 policy gate, BLAKE3 stamp-verified `fs_read` /
  `fs_edit` / `fs_write`, gitignore-aware `code_search`, deterministic `replay [--fault]` over
  `SimFs`, and isolated `ReadOnlyVerifier`.
