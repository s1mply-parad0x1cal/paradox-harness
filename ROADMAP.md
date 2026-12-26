# `paradox-harness` (`pdxh`) Roadmap

This document tracks what is shipped in `pdxh`, what blocks `v1.0.0`, what is deferred to `v1.1+`,
and what is intentionally out of scope.

---

## 1. Shipped Architecture Baseline (`v0.1.0` -> `v0.9.2`)

`pdxh` is already a daily-driver, offline-verified Linux x86-64 harness compiled with pinned
**Blood `0.0.23`** into a single executable linking dynamically only against `libc.so.6` and
`libm.so.6`:

- **3-Zone KV-Prefix Pipeline & Anchored 64-Bit Compaction:** Frozen Zone 0 (`SOUL.md`, `USER.md`,
  `AGENTS.md`, `MEMORY.md` cap, pinned skill summaries, 7 tool schemas), append-only Zone 1
  trajectory with non-destructive BLAKE3 projection compaction (`/compact`), and ephemeral Zone 2
  reasoning streaming (`<think>` / `reasoning_content` kept out of history) with dynamic generation
  reserve budgeting and split-port `/verify` routing.
- **Transactional Pinned VFS & SQLite WAL Ledger:** `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS)`
  descriptor traversal, `F_SETLEASE` read leases (with `statx` + BLAKE3 fallback), `0700`
  `.pdxh/stage/` staging with `renameat2` publication, and `synchronous=FULL` SQLite WAL
  `mutation_intents` powering crash reconciliation, verified `/undo`, and synchronized `/rewind`.
- **Zero-External-Binary Kernel Sandbox:** Native `pdxh __sandbox_init` and `__git_sandbox`
  supervisors using unprivileged `user`/`mount`/`pid`/`net`/`ipc`/`uts` namespaces, `pivot_root`,
  OverlayFS `userxattr` (with sealed `memfd` fallback), isolated `.pdxh/build-cache/` + read-only
  `.toolchain` passthrough, `0000` secret masks, `close_range`, `pidfd` deadline enforcement, and an
  x86-64 BPF `seccomp` syscall allowlist.
- **Formal Proofs, Governance & Automation:** Exhaustive finite-state model checks via `pkg/verify`
  (`src/gate/model_spec.blood`, `src/control/compact_spec.blood`), strict 9-key XDG TOML config
  with BLAKE3 workspace trust (`pdxh trust`), zero-Zone-0 Markdown prompt templates (`/prompts`),
  structured `--json` NDJSON headless mode with deterministic exit codes `0..5`, and out-of-checkout
  Blood `0.0.23` caching with Ubuntu 24.04 CI, release packaging, and Arch `PKGBUILD`.

---

## 2. Active Milestone — `v1.0.0` Public Stabilization Gate

Before cutting `v1.0.0`, work focuses exclusively on hardening, interoperability, and operational
polish rather than surface-area expansion:

- **External Tester Compatibility Matrix (`pdxh doctor --json`):** Collect and verify real host
  reports across Linux kernels (`>= 5.9`), filesystems (`ext4`, `Btrfs`, `ZFS`, `tmpfs`), and
  distro sandboxing policies (including Ubuntu 24.04+ AppArmor unprivileged user-namespace
  profiles and Debian `/etc/alternatives` toolchains).
- **Local OpenAI-Compatible Server Interop Audit:** Validate `/v1/models` context-window discovery,
  split-port `/verify` KV retention, reasoning stream splitting, and SSE `usage.cached_tokens`
  reporting across `paradox-engine`, `llama-server`, `llama-swap`, and `vLLM`.
- **System Package Polish:** Verify clean-account system installs (Arch `makepkg -si` and tarball
  deployments without `~/.local/share/pdxh`) end to end, confirming `$XDG_DATA_DIRS` /
  `/usr/share/pdxh/templates/prompts` fallback lookup alongside `$XDG_DATA_HOME` (landed in
  `v0.9.1`) and fail-closed tag-vs-`--version` + compiler-pin checks in `scripts/package-release.sh`
  (landed in `v0.9.1`–`v0.9.2`).
- **`v1.0.0` Release Exit Criteria:**
  1. Zero open high-severity friction or safety regressions across real dogfooding sessions.
  2. Deterministic offline native regression tests added for every reported bug.
  3. A 48-hour interface freeze prior to tagging covering CLI flags, `config.toml` keys,
     `.pdxh/ledger.db` schema, `.pdxh/approve.sock` JSON framing, and `--json` NDJSON event fields.

---

## 3. Post-`1.0` Horizon (`v1.1+`)

Planned post-`1.0` capabilities that preserve the single-binary, loopback-only, zero-Zone-0-bloat
architecture:

- **Physical 128K–256K Long-Context Validation:** Empirical multi-hour session stress testing and
  adaptive token-density calibration at large physical context windows.
- **Optional cgroup v2 Resource Scopes:** Opt-in `MemoryMax` / `CPUQuota` accounting for sandboxed
  process trees when running under systemd user managers, complementing per-process `rlimit` bounds.
- **Optional Opt-In MCP Client (`pkg/jsonrpc`):** Local stdio/Unix-socket MCP client loaded strictly
  on demand so optional external tool schemas never bloat default Zone 0 prefixes.
- **Upstream Blood Compiler Tracking:** Track pinned pre-alpha Blood releases smoothly toward Blood
  `1.0` while keeping CI, release scripts, and linkage invariants green.

---

## 4. Explicit Non-Goals (Out of Scope by Design)

Proposals that cross these boundaries will be declined so the threat model and operational footprint
stay auditable:

- **Cloud LLM OAuth, Billing, or Telemetry:** No cloud provider account login, remote API key
  vaulting, analytics beacons, or outbound update checks.
- **Direct Public-Internet HTTPS in `pdxh`:** Loopback `127.0.0.1` with `http.TlsNone` is
  intentional; Blood's pre-alpha `pkg/tls` and `std.crypto` are unaudited. Remote workers belong
  behind an audited local TLS/auth proxy (`ssh -L`, WireGuard, Caddy, nginx, or HAProxy).
- **Embedded Scripting Runtimes or Extra Dynamic Libraries:** No embedded Python/Node runtimes and
  no dynamic shared library dependencies beyond `libc.so.6` and `libm.so.6`.
- **Silent Fallback to an Unsandboxed Host Shell:** Sandbox setup failures (`unshare`, `pivot_root`,
  `seccomp`, namespace restrictions) must fail closed with actionable diagnostics rather than
  quietly executing commands on the host.
