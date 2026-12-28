# Contributing to `paradox-harness` (`pdxh`)

Thank you for contributing to `pdxh`. Because `pdxh` enforces local filesystem, transaction, and
sandbox boundaries in a pre-alpha systems language, every change is held to strict scope,
ownership, architectural, and offline verification standards.

---

## 1. Scope & Issue-First Policy

- **Direct PRs Welcome:** Bug fixes with deterministic regression tests, documentation improvements,
  test coverage, and items explicitly tracked on [ROADMAP.md](ROADMAP.md).
- **Approved Issue Required First:** Open and align on an Issue **before** writing code for any new
  CLI subcommand or flag, model tool, `config.toml` key, `.pdxh/ledger.db` schema migration, or
  approval/NDJSON protocol change.
- **Out-of-Scope Boundaries:** Review the **Explicit Non-Goals** section of [ROADMAP.md](ROADMAP.md)
  (no cloud OAuth/telemetry, no direct public-internet HTTPS via unaudited `pkg/tls`, no embedded
  JS/Python runtimes or extra dynamic libraries, and no unsandboxed host-shell fallback).

---

## 2. License & Provenance Attestation (Inbound=Outbound MIT + DCO Affirmation)

All contributions are submitted under the repository's **MIT License** ([LICENSE](LICENSE))
(inbound=outbound MIT). Every contributor must certify **Developer Certificate of Origin (DCO) v1.1**
provenance: the contribution is your original work (or you have the right to submit it under a
compatible license), contains no unattributed or copyleft-incompatible code, and may be
redistributed permanently as part of this project.

Adding a `Signed-off-by:` trailer (`git commit -s`) is encouraged as a Git best practice rather
than a blocking `ci.yml` check during pre-1.0 testing. Provenance and human-review accountability are
enforced via the required attestation checkboxes and pasted verification receipts in
[.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md).

---

## 3. AI-Assisted & Agentic Contribution Policy (Human Accountability)

Using coding agents—including dogfooding `pdxh` itself—is welcome, provided the human contributor
retains full engineering accountability:

- **Full Comprehension & Ownership:** The human submitter must read and understand every changed
  line, run the full local native verification gate themselves, and be able to explain every
  architectural, concurrency, and security implication during code review.
- **Explicit Disclosure:** Disclose agent/model assistance in the PR description (via an
  `Assisted-by:` note and the PR template checklist).
- **Zero Tolerance for Unreviewed Dumps:** Unreviewed multi-file agent dumps, hallucinated
  dependencies, weakened sandbox/test assertions, or speculative refactors unrelated to the linked
  issue will be closed without maintainer rework.

---

## 4. Host Prerequisites & Pinned Toolchain

`pdxh` targets **Linux x86-64** (`kernel >= 5.9`) and pins **Blood `0.0.25`**. Do not submit changes
tested only against an unpinned `dev` compiler build. Use Blood's default user cache or set
`BLOOD_CACHE_DIR` outside the checkout, and unset any legacy checkout-local `XDG_CACHE_HOME`.

1. Ensure Clang/LLD (`clang`, `lld`), `binutils` (`readelf`), `git`, `curl`, `tar`, and `sha256sum`
   are installed.
2. Bootstrap the pinned Blood `0.0.25` compiler into `.toolchain/`:
   ```sh
   ./scripts/bootstrap-toolchain.sh
   export PATH="$PWD/.toolchain:$PATH"
   export BLOOD_CC="$(command -v clang)"
   blood --version   # must report blood 0.0.25
   blood pkg fetch
   ```
3. Before relying on unfamiliar Blood `0.0.25` syntax or package APIs, consult
   `.toolchain/share/skill/SKILL.md`, `blood guide list`, `blood guide packages`, and
   `blood show --sig <symbol>`.

---

## 5. Architectural Invariants

See [AGENTS.md](AGENTS.md) and [src/ffi/AGENTS.md](src/ffi/AGENTS.md) for concise operational rules:

1. **Single Package Layout:** Keep one root `package.blood`, production modules under `src/`, and
   automated tests in sibling `src/**/*_tests.blood`, `src/**/*_spec.blood`, or `tests/*.blood`.
2. **FFI & `unsafe` Isolation:** Confine all POSIX/Linux FFI and raw syscall declarations strictly
   to `src/ffi/posix.blood`. Core logic, context budgeting, policy gates, ledger transactions, and
   tools must remain safe, pure/effect-typed Blood with explicit `needs { ... }` capability rows
   wired at `main` or `test` roots.
3. **Minimal Binary Linkage:** `./pdxh` must link dynamically **only** against `libc.so.6` and
   `libm.so.6`. Do not add native C library dependencies (`libsqlite3`, `libcurl`, `libseccomp`,
   `openssl`, etc.).
4. **Loopback-Only Transport:** Inference requests may connect only to `127.0.0.1:<port>` using
   `http.LiteralLookup`, no redirects, and `http.TlsNone` (see [SECURITY.md](SECURITY.md)).
5. **3-Zone Context & KV Stability:** Freeze Zone 0 (`Context.prefix` + `Context.tools`) once per
   session. Dynamic skills, nested `AGENTS.md` attachments, `/prompts`, compaction checkpoints,
   `!cmd` staged checks, and `[rewind summary]` blocks belong in Zone 1 (`Context.messages`). Keep
   `<think>` / `reasoning_content` separate from assistant message history.
6. **Mandatory Gate & WAL Routing:** Route every model tool call through `gate.pre_execute` and
   `post_execute`. Fail closed on unanswered or malformed approvals. Journal `PENDING` pre-images
   in SQLite WAL (`synchronous=FULL`) before mutating workspace files, use additive `BEGIN IMMEDIATE`
   migrations, and require matching status-`0` receipts for completion claims and `/verify`.
7. **Offline Deterministic Tests:** Automated tests must run 100% offline using ephemeral loopback
   sockets, PTYs, `MemFs`/`SimFs`, or `TempDir` fixtures—never requiring a live LLM worker or GPU,
   and never using `Clock.sleep` (`sleep_in_test` lint is enforced).

---

## 6. Required PR Verification Gates

Validate against local CI **before pushing or opening a PR**—do not rely on remote GitHub Actions
as the first validation pass. Run `./scripts/ci_local.sh --docker` (Ubuntu 24.04 container parity
matching `.github/workflows/ci.yml`) or `./scripts/ci_local.sh` (native host) to execute the full
build, test, lint, ELF linkage, and release-package/install smoke suite in an isolated temp copy
without dirtying your working tree.

When running steps manually, always rebuild `./pdxh` **before** running `blood test --engine native`
so subprocess tests (`__sandbox_init`, `__git_sandbox`, `doctor`, `cache`, `export`, PTY sessions)
execute the freshly built binary:

```sh
if [ -x .toolchain/blood ]; then export PATH="$PWD/.toolchain:$PATH"; fi
export BLOOD_CC="$(command -v clang)"

BLOOD_CPU=generic blood check
BLOOD_CPU=generic blood build -o ./pdxh
blood test --engine native          # require failed=0 skipped=0 refused=0
blood lint src tests                # require 0 lint findings
readelf -d ./pdxh | grep NEEDED     # require ONLY libc.so.6 and libm.so.6
PDXH_ENGINE_PORT=1 ./pdxh doctor    # require FAIL 0
./pdxh replay fixtures/inspect.sse  # require "replay: 6 messages"
```

If touching packaging or installation scripts (`scripts/*.sh`, `packaging/`), also run the offline
release round-trip check:

```sh
./scripts/package-release.sh --version ci-smoke
TMP_PREFIX="$(mktemp -d)"
PDXH_ENGINE_PORT=1 ./scripts/install.sh --from-dist dist --prefix "$TMP_PREFIX"
PDXH_ENGINE_PORT=1 "$TMP_PREFIX/pdxh" doctor
./scripts/install.sh --prefix "$TMP_PREFIX" --uninstall
rm -rf "$TMP_PREFIX" dist
```

---

## 7. Sanitization & Repository Hygiene

Never commit `.blood/`, `.toolchain/`, `.pdxh/`, `dist/`, compiled binaries (`./pdxh`), SQLite
databases/WALs, scratch logs, hardcoded `/home/<user>` paths, machine hostnames, or personal
workstation model aliases. Run a quick sanitization scan on your diff and verify `git status
--short` and `git diff --cached` before opening a pull request.
