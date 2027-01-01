# `pdxh` Architecture & Safety Guarantees

<p align="center">
  <img src="assets/architecture.svg" alt="pdxh three-pillar architecture diagram: 3-Zone KV Prefix Pipeline, Transactional Workspace VFS, and Native Kernel Sandbox Isolation" width="100%" />
</p>

`pdxh` mediates between an untrusted language model served on `127.0.0.1` and a local source
checkout on Linux x86-64. Every capability boundary—prompt assembly, file publication, shell/Git
execution, authorization, and post-turn verification—is enforced in a single statically structured
Blood `0.0.29` binary linking dynamically only against `libc.so.6` and `libm.so.6`.

---

## 1. Three-Zone KV-Prefix Context Layout

- **Zone 0 (Frozen Prefix):** Assembled once per session from the built-in runtime prompt, optional
  scrubbed workspace `SOUL.md`, `USER.md`, `AGENTS.md`, the first 150 lines of `MEMORY.md`, pinned
  `skills/*/SKILL.md` YAML summaries, and the 7 JSON tool schemas (`fs_read`, `fs_edit`,
  `fs_write`, `code_search`, `git_inspect`, `shell_exec`, `harness_ctl`). Zone 0 never mutates across
  100+ turns, compactions, `/verify` calls, or live `/model <id>` switches, maximizing worker KV
  prefix reuse.
- **Zone 1 (Durable Trajectory & Non-Destructive Projections):** Append-only user/assistant/tool
  turns, on-demand skill bodies, subtree `subdir/AGENTS.md` attachments, staged `!<cmd>` checks,
  and `[rewind summary]` blocks. Automatic and manual `/compact` create BLAKE3-verified projection
  checkpoints that replace older eligible status-`0` tool outputs with compact markers (preserving
  file stamps and call/result pairing) without mutating the durable transcript in SQLite.
- **Zone 2 (Ephemeral Stream & Dynamic Generation Reserve):** `<think>` / `reasoning_content` is
  streamed live to the TUI preview (`Ctrl+O`) or `PDXH_VERBOSE=1` stderr and stripped from
  subsequent requests. Dynamic generation budgeting shrinks `max_tokens` to fit the pressure
  ceiling (`PDXH_CONTEXT_PRESSURE`, default `70,85,95`) while reserving follow-up headroom.

---

## 2. Transactional Pinned VFS, SQLite WAL & Synchronized `/rewind`

- All workspace opens traverse from a pinned directory descriptor via
  `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV)`, refusing symlinks, mount
  crossings, special files, and hard-linked regular files (`st_nlink != 1`).
- `fs_edit` requires the latest whole-file BLAKE3 stamp (`b3-...`) observed by the current session.
  Replacements stage into mode-`0600` `.pdxh/stage/` descriptors, `fsync`, verify `F_SETLEASE` /
  `statx` + byte identity, publish atomically (`RENAME_NOREPLACE` for new files and exports), and
  `fsync` parent directories under `.pdxh/workspace.lock`.
- Every mutation or reversal journals a `PENDING` intent in `.pdxh/ledger.db` (SQLite WAL,
  `synchronous=FULL`) with full pre-images before touching disk. Tool receipts record explicit
  lifecycle codes (`0` committed, `1` failed/rejected, `100` dry-run staged, `101` undone, `102`
  abandoned).
- Startup reconciles interrupted `PENDING` intents against live bytes; `/undo` reverses individual
  turns; `/rewind <turn> [--note "..."]` validates the full multi-turn reverse chain against live
  disk bytes and reverses all post-`<turn>` committed file edits before forking at `<turn>` so disk
  state and conversation history cannot drift apart.

---

## 3. Zero-Dependency Kernel Sandbox & Self-Hosting Build Cache

- Every `shell_exec` and operator `!cmd` / `!!cmd` runs inside a fresh `pdxh __sandbox_init`
  process with private `user`, `mount`, `pid`, `net`, `ipc`, and `uts` namespaces, UID/GID `1000`
  mapping, `pivot_root`, read-only `/usr` (plus read-only `/etc/alternatives` where present),
  OverlayFS `userxattr` (or sealed `memfd` fallback), `0000` masks over `.pdxh*`, `.git`, `.env*`,
  `.ssh`, `.aws`, `.codex`, `.agents`, `.gitattributes`, `.gitmodules`, and credential files,
  `close_range(3, ~0U, 0)`, `PR_SET_PDEATHSIG(SIGKILL)` + monotonic `pidfd` deadline supervision,
  `rlimit` profiles (`build` default vs `strict`), and a native x86-64 BPF `seccomp` allowlist
  blocking sockets, mounts, namespace syscalls, `ptrace`, `ioctl`, and `PR_SET_PDEATHSIG` resets.
- `git_inspect` runs `/usr/bin/git` directly via `execve` inside `__git_sandbox` (read-only mount,
  network, and PID namespaces) with hooks, external diffs, textconv, fsmonitor, credential helpers,
  and all network protocols (`protocol.allow=never`) disabled, keeping `.git` completely
  inaccessible to `shell_exec` and file tools.
- Disk-backed `shell_exec` runs mount an isolated `0700` `.pdxh/build-cache/{xdg,target}`
  (`PDXH_BUILD_CACHE=on|off|true|false`, `PDXH_CACHE_MAX_MIB=2048` quota) while keeping
  `/work/.pdxh` masked `0000`, and expose `<workspace>/.toolchain` read-only
  (`MS_RDONLY | MS_NOSUID | MS_NODEV`) when present so `pdxh` can self-host compiler checks inside
  the sandbox without allowing `.toolchain` edits. Blood writes to `/cache/xdg/blood` inside the
  sandbox, backed by `.pdxh/build-cache/xdg/blood`. `pdxh cache clean` wipes cached artifacts
  (including any legacy `.pdxh/build-cache/blood` directory).

---

## 4. Split Verifier & Model-Checked Authorization

- Finite authorization and compaction invariants are exhaustively model-checked offline with
  `pkg/verify` (`src/gate/model_spec.blood`, `src/control/compact_spec.blood`).
- Automatic verification first checks operator-declared receipt expectations. Offline
  attestation requires exact successful shell checks after the final mutation and
  does not rely on model verdicts.
- `/verify` and `harness_ctl(verify_subagent)` provide advisory evaluations of scrubbed status-`0` SQLite receipts in
  a tool-free request, routing to `PDXH_VERIFIER_PORT` / `PDXH_VERIFIER_MODEL` when configured so
  verification never evicts the primary coding model's KV cache or overwrites its `u.prompt` budget
  anchor.

---

## 5. Loopback Transport & Residual POSIX Boundaries

- Inference connects **only** to `http://127.0.0.1:<port>/v1/...` with `http.LiteralLookup`, no
  redirects, and `http.TlsNone` (Blood `0.0.29`'s userspace `pkg/tls` and `std.crypto` are
  unaudited; terminate TLS externally if bridging a remote host).
- Advisory `flock`/`F_SETLEASE` locks, OverlayFS lower layers, initial secret-mask scans, and
  heuristic credential scrubbing reduce accidental and model-driven hazards but do not defend
  against a hostile same-UID local process actively racing filesystem paths. See
  [SECURITY.md](../SECURITY.md) for the complete threat model and reporting policy.
