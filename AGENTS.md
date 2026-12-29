# Working on `paradox-harness` (`pdxh`)

Ask the user for approval before starting any live inference run (including local smoke tests and
verifier calls). Keep automated tests strictly offline and CPU-only.

Read [docs/blood-cheatsheet.md](docs/blood-cheatsheet.md) first for Blood `0.0.26` syntax/effect
deltas, `provide { ... }` / `SimClock` test patterns, and `blood show --sig --docs` discovery.

## Project & Toolchain

- Single Blood `0.0.26` package (`package.blood`) with modules under `src/` and unit/spec tests in
  sibling `*_tests.blood` / `*_spec.blood` files or `tests/`.
- Bootstrap the pinned compiler via `./scripts/bootstrap-toolchain.sh` (into `.toolchain/`).
  Consult `.toolchain/share/skill/SKILL.md`, `blood guide list`, `blood guide packages`, and
  `blood show --sig <symbol>` before relying on pre-alpha Blood syntax or package APIs.
- Use Blood `0.0.26`'s out-of-checkout cache (default user cache or external `BLOOD_CACHE_DIR`);
  unset any legacy checkout-local `XDG_CACHE_HOME` override.
- Compile with `BLOOD_CPU=generic`. The single `./pdxh` binary must link dynamically **only**
  against `libc.so.6` and `libm.so.6`.

## Mandatory Verification Sequence (Order Matters)

Use a two-speed verification loop to avoid redundant full native rebuilds during iteration:

- **Inner loop (fast iteration):**
  ```sh
  BLOOD_CPU=generic blood check
  blood test -k <suite> --engine native   # rebuild ./pdxh first only if src/ffi/ or CLI entrypoints changed
  ```
- **Outer / handoff gate (mandatory before committing or releasing):**
  ```sh
  if [ -x .toolchain/blood ]; then export PATH="$PWD/.toolchain:$PATH"; fi
  export BLOOD_CC="$(command -v clang)"
  ./scripts/check-pins-and-provenance.sh --pins --self-test
  BLOOD_CPU=generic blood check
  BLOOD_CPU=generic blood build -o ./pdxh
  blood test --engine native
  blood lint src tests
  readelf -d ./pdxh | grep NEEDED
  ```

**Why build runs before tests:** Native sandbox, doctor, cache, export, and PTY tests re-exec
`./pdxh` directly (including `./pdxh __sandbox_init` and `./pdxh __git_sandbox`). Running
`blood test --engine native` against a stale `./pdxh` binary tests old sandbox/CLI code.

Check `executed`, `passed`, `failed`, `skipped`, and `refused` counts (require `failed=0 skipped=0
refused=0`) and `0` lint findings before advancing or handing off.

- **Mandatory Pre-Push Local CI Gate:** Always validate against local CI **before every `git push`
  or PR update**—never push to remote GitHub Actions as the first validation pass. Run:
  - `./scripts/ci_local.sh --docker` (mandatory before push/PR/release when Docker is available: exact Ubuntu 24.04 `paradox-ci-noble:host` Clang 18 / lld / glibc 2.39 parity, pin/provenance self-test, native tests, lexicon lint, ELF check, and `package-release.sh --skip-checks` + `install.sh` + `pdxh doctor` smoke without dirtying the checkout)
  - `./scripts/ci_local.sh` (fast native equivalent when Docker is unavailable or during inner-loop checks)
  - `./scripts/check-pins-and-provenance.sh --provenance --base <base-sha> --head HEAD` (validates Hybrid AI-only commit trailers and production-to-test delta before opening/updating a PR)

## Module Map

- `src/cli/` — CLI flag parsing, subcommand dispatch (`trust`, `replay`, `doctor`, `cache`, `export`, `--worktree`), and non-TUI live runner.
- `src/core/` — Session loop, SQLite WAL ledger, transcript persistence, `/undo`, and `/rewind`.
- `src/control/` — 3-Zone context assembly, token budgeting, compaction/projections, `/prompts`.
- `src/engine/` — Loopback `127.0.0.1` HTTP/SSE client, streaming splitter, telemetry, verifier, NDJSON events.
- `src/gate/` — Tool authorization policy, approval gates (TTY + `.pdxh/approve.sock`), `pkg/verify` proofs.
- `src/tools/` — `fs_read`/`fs_edit`/`fs_write`, `code_search`, `git_inspect`, `shell_exec`, `doctor`, `cache`, `!cmd`.
- `src/ui/` — Full-screen TUI state/renderer, plain console mode, model/session pickers, `/context`.
- `src/workspace/` — XDG/repo TOML config, BLAKE3 workspace trust, mutation intents, `--worktree`.
- `src/ffi/` — Isolated POSIX/Linux FFI, pinned `openat2` VFS, `__sandbox_init`, `__git_sandbox` (see `src/ffi/AGENTS.md`).

## Hard Invariants & Prohibited Patterns

- **Frozen Zone 0:** Assemble Zone 0 (`Context.prefix` + `Context.tools`) once per session; never
  mutate it mid-session. Dynamic skills, nested `AGENTS.md`, `/prompts`, staged `!cmd` outputs, and
  steering belong in Zone 1 only. Keep `<think>` / `reasoning_content` out of assistant history.
- **Effect & FFI Hygiene:** Keep policy, parsing, and state transitions pure. Declare capabilities
  in `needs` and wire providers at `main` / `test` roots. Confine all POSIX FFI and unsafe code to
  `src/ffi/`. Use `std.SecureMap` for external keys; prefer first-party packages.
- **Loopback-Only Transport:** Connect only to `127.0.0.1:<port>` (`http.LiteralLookup`, no
  redirects, `http.TlsNone`). Never introduce unaudited TLS or external network dependencies.
- **Mandatory Tool Gating & WAL:** Route every tool through `gate.pre_execute` and `post_execute`.
  Fail closed on unanswered/malformed approvals. Journal `PENDING` pre-images before disk mutations
  and require matching status-`0` receipts for completion claims.
- **Additive Ledger Migrations:** Any `.pdxh/ledger.db` schema change must be additive inside a
  `BEGIN IMMEDIATE` transaction and preserve compatibility with prior ledgers.
- **Zero `Clock.sleep` in Tests:** `sleep_in_test` lint is enforced against real wall-clock sleeps.
  Intercept virtual time via `SimClock` / `std.sys.Clock.Test` (`Clock.Fixed`) in simulated tests,
  and synchronize native subprocesses via `pidfd`, socket/PTY EOF, or explicit frame events.
- **Offline Tests Only:** Never start live GPU inference workers during automated test suites.
- **Sanitization & Repo Hygiene:** Keep `src/`, `tests/`, and docs free of personal `/home/...`
  paths, machine hostnames, and private model aliases. Keep `.toolchain/`, `.blood/`, `.pdxh/`,
  `dist/`, `./pdxh`, ledgers, and scratch logs out of Git.
