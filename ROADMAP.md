# `paradox-harness` (`pdxh`) Roadmap

This document tracks what is shipped in `pdxh` `v1.0.0`, the completed `v1.0.0` stabilization gate,
what is deferred to `v1.1+`, and what is intentionally out of scope.

---

## 1. Shipped Architecture Baseline (`v0.1.0` -> `v1.0.0`)

`pdxh` is a production-stabilized, offline-verified Linux x86-64 harness compiled with pinned
**Blood `0.0.26`** into a single executable linking dynamically only against `libc.so.6` and
`libm.so.6`:

- **3-Zone KV-Prefix Pipeline & Anchored 64-Bit Compaction:** Frozen Zone 0 (`SOUL.md`, `USER.md`,
  `AGENTS.md`, `MEMORY.md` cap, pinned skill summaries, 7 tool schemas), append-only Zone 1
  trajectory with non-destructive BLAKE3 projection compaction (`/compact`), and ephemeral Zone 2
  reasoning streaming (`<think>` / `reasoning_content` / `reasoning` kept out of history) with
  dynamic generation reserve budgeting and split-port `/verify` routing.
- **Transactional Pinned VFS & SQLite WAL Ledger:** `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV)`
  descriptor traversal, `F_SETLEASE` read leases (with `statx` + BLAKE3 fallback), `0700`
  `.pdxh/stage/` staging with `renameat2` publication, and `synchronous=FULL` SQLite WAL
  `mutation_intents` powering crash reconciliation, verified `/undo`, and synchronized `/rewind`.
- **Zero-External-Binary Kernel Sandbox:** Native `pdxh __sandbox_init` and `__git_sandbox`
  supervisors using unprivileged `user`/`mount`/`pid`/`net`/`ipc`/`uts` namespaces, `pivot_root`,
  OverlayFS `userxattr` (with sealed `memfd` fallback), recursive `mount_setattr` read-only `/usr`
  submount locking, isolated `.pdxh/build-cache/` + read-only `.toolchain` passthrough, `0000`
  secret masks, `close_range`, `pidfd` deadline enforcement, and an x86-64 BPF `seccomp` syscall
  allowlist.
- **Formal Proofs, Governance & Automation:** Exhaustive finite-state model checks via `pkg/verify`
  (`src/gate/model_spec.blood`, `src/control/compact_spec.blood`), strict 10-key XDG TOML config
  with BLAKE3 workspace trust (`pdxh trust`), zero-Zone-0 Markdown prompt templates (`/prompts`),
  structured `--json` NDJSON headless mode with deterministic exit codes `0..5`, and out-of-checkout
  Blood `0.0.26` caching with Ubuntu 24.04 CI, release packaging, and Arch `PKGBUILD`.

---

## 2. Completed Milestone — `v1.0.0` Public Stabilization Gate

`v1.0.0` completed the hardening, multi-runtime interoperability, cross-distro/filesystem
verification, and system-packaging gate without expanding the trusted surface:

- **Multi-Host, Kernel, Filesystem & AppArmor Compatibility (`pdxh doctor --json`):** Verified
  portable `BLOOD_CPU=generic` binaries (`GLIBC_2.38` symbol ceiling across `glibc 2.39`–`2.44`)
  across Arch Linux, Debian 13 (`trixie`), Proxmox VE, and Ubuntu 24.04 LTS kernels (`6.8`–`7.4`)
  and across `ext4`, `Btrfs`, `XFS`, `tmpfs`, `fuse-overlayfs`, and 1-deep/2-deep kernel
  `OverlayFS` mounts—including automatic `OverlayFS -> sealed memfd` fallback on nested non-`samefs`
  overlays, recursive `mount_setattr` read-only locking when `/usr` carries submounts, and
  fail-closed `CLONE_NEWUSER` classification with actionable AppArmor/sysctl remediation hints under
  Ubuntu 24.04 AppArmor and unnested unprivileged LXC containers.
- **Local OpenAI-Compatible Server Interop & Split-Verifier KV Retention:** Verified `/v1/models`,
  `/v1/paradox/state`, and `llama-server` `/props` (`default_generation_settings.n_ctx` taking
  precedence over `/v1/models` `meta.n_ctx_train`) context-window discovery (`8K`–`128K`),
  ephemeral reasoning stream splitting (`<think>`, `delta.reasoning_content`, and `delta.reasoning`
  isolated from `response.answer` and Zone 1 history), SSE KV-cache telemetry
  (`prompt_tokens_details.cached_tokens`, `usage.cached_tokens`, and `timings.cache_n`), and
  split-model `/verify` KV prefix preservation across live loopback `paradox-engine`, `llama-swap`,
  `llama-server`, and `Strata` workers plus offline `vLLM` wire-protocol regression suites.
- **System Package & Clean-Account Verification:** Verified Arch Linux `makepkg` builds (`prepare`,
  offline `build`, native `check` + `blood lint` + `readelf -d` `libc.so.6`/`libm.so.6` linkage
  gate, `package`), tarball `install.sh` deployments, and clean-account `/prompts` discovery via
  `$XDG_DATA_DIRS` (`/usr/share/pdxh/templates/prompts`) and binary-adjacent
  `<prefix>/share/pdxh/templates/prompts` fallback with zero `~/.local/share/pdxh` state.
- **`v1.0.0` Stabilization & Interface Freeze Contracts:** Added deterministic offline native
  regression tests for every stabilization finding (`161/161` passing, `0` lint findings) and froze
  CLI flags, 10-key `config.toml`, additive `.pdxh/ledger.db` WAL schema, `.pdxh/approve.sock` JSON
  framing, and `--json` NDJSON event contracts for `1.0.x`.

---

## 3. Post-`1.0` Horizon (`v1.1+`)

The `v1.1` review series separates module cleanup, typed tool calls and snapshot compatibility,
config and trust proofs with offline protocol fixtures, and first-party change attestation.
The [attestation command](docs/reference.md#offline-change-attestation) connects signed-off
self-hosted commits to WAL edits and fresh verification receipts. External contributions
continue through [specification and bug reports](CONTRIBUTING.md).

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
