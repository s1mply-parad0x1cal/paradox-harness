# Contributing to `paradox-harness` (`pdxh`)

Thank you for contributing to `pdxh`. Because `pdxh` enforces local filesystem, transaction, and
sandbox boundaries in a pre-alpha systems language, every change is held to strict architectural
and offline verification invariants.

---

## 1. Host Prerequisites & Pinned Toolchain

`pdxh` targets **Linux x86-64** (`kernel >= 5.9`) and pins **Blood `0.0.23`**. Do not submit changes
tested only against an unpinned `dev` compiler build. Use Blood's default user cache or set
`BLOOD_CACHE_DIR` outside the checkout. Remove any old checkout-local `XDG_CACHE_HOME` override.

1. Ensure Clang/LLD (`clang`), `git`, `curl`, `tar`, and `sha256sum` are installed.
2. Bootstrap the pinned Blood `0.0.23` compiler into `.toolchain/`:
   ```sh
   ./scripts/bootstrap-toolchain.sh
   export PATH="$PWD/.toolchain:$PATH"
   export BLOOD_CC="$(command -v clang)"
   blood --version   # must report blood 0.0.23
   blood pkg fetch
   ```
3. Before relying on unfamiliar Blood `0.0.23` syntax or package APIs, consult
   `.toolchain/share/skill/SKILL.md`, `blood guide list`, `blood guide packages`, and
   `blood show --sig <symbol>`.

---

## 2. Architectural Invariants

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
   session. Dynamic skills, nested `AGENTS.md` attachments, compaction checkpoints, `!cmd` staged
   checks, and `[rewind summary]` blocks belong in Zone 1 (`Context.messages`). Keep `<think>` /
   `reasoning_content` separate from assistant message history.
6. **Mandatory Gate & WAL Routing:** Route every model tool call through `gate.pre_execute` and
   `post_execute`. Fail closed on unanswered or malformed approvals. Journal `PENDING` pre-images
   in SQLite WAL (`synchronous=FULL`) before mutating workspace files, and require matching
   status-`0` receipts for completion claims and `/verify`.
7. **Offline Deterministic Tests:** Automated tests must run 100% offline using ephemeral loopback
   sockets, PTYs, `MemFs`/`SimFs`, or `TempDir` fixtures—never requiring a live LLM worker or GPU.

---

## 3. Mandatory Pre-Submission Verification Sequence

Always rebuild `./pdxh` **before** running `blood test --engine native` so subprocess tests
(`__sandbox_init`, `__git_sandbox`, `doctor`, `cache`, `export`, PTY sessions) execute the freshly
built binary:

```sh
export PATH="$PWD/.toolchain:$PATH"
export BLOOD_CC="$(command -v clang)"

BLOOD_CPU=generic blood check
BLOOD_CPU=generic blood build -o ./pdxh
blood test --engine native          # require failed=0 skipped=0 refused=0
blood lint src tests                # require 0 lint findings
PDXH_ENGINE_PORT=1 ./pdxh doctor    # require FAIL 0
./pdxh replay fixtures/inspect.sse  # require "replay: 6 messages"
readelf -d ./pdxh | grep NEEDED     # require ONLY libc.so.6 and libm.so.6
```

If touching packaging or installation scripts (`scripts/*.sh`), also run the offline release
round-trip check:

```sh
./scripts/package-release.sh --version ci-smoke
TMP_PREFIX="$(mktemp -d)"
PDXH_ENGINE_PORT=1 ./scripts/install.sh --from-dist dist --prefix "$TMP_PREFIX"
PDXH_ENGINE_PORT=1 "$TMP_PREFIX/pdxh" doctor
./scripts/install.sh --prefix "$TMP_PREFIX" --uninstall
rm -rf "$TMP_PREFIX" dist
```

---

## 4. Repository Hygiene

Never commit `.blood/`, `.toolchain/`, `.pdxh/`, `dist/`, compiled binaries (`./pdxh`), SQLite
databases/WALs, scratch logs, hardcoded `/home/<user>` paths, machine hostnames, or personal
workstation model configurations. Verify `git status --short` and `git diff --cached` before every
commit.
