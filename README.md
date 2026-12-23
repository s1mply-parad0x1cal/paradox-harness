# paradox-harness (`pdxh`)

A local Blood agent harness for the OpenAI-compatible streaming endpoint of
`paradox-engine`. The current working directory is the workspace. Run the
binary from a trusted project directory. Inference goes only to
`http://127.0.0.1:<port>/v1/chat/completions` with literal address lookup,
no redirects and the `http.TlsNone` provider.

## Build and offline tests

Use [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19)
and its adjacent `std-store/`. Tested on Linux x86-64 with Clang and LLD
23.1.7. Use an installed compiler or unpack the release into
`.toolchain/`. Build the binary before tests so the native tests exercise
the current namespace launcher.

```sh
if [ -x .toolchain/blood ]; then export PATH="$PWD/.toolchain:$PATH"; fi
export BLOOD_CC="$(command -v clang)"
export XDG_CACHE_HOME="$PWD/.blood/cache"
blood pkg fetch
blood check
blood build -o ./pdxh
blood test --engine native
blood lint src tests
./pdxh replay fixtures/inspect.sse
```

Only the initial package fetch needs GitHub. Offline tests exercise real
Unix sockets, shell commands and a Clang compile. Use a Linux x86-64
host with a merged `/usr`, glibc with pidfd wrappers, user namespaces,
tmpfs, procfs, seccomp, `openat2`, `renameat2` and `close_range`.
The launcher needs no external sandbox, timeout utility, Python or
libseccomp. Shell commands still need `/bin/sh` and their chosen tools.
The optional Git integration and live smoke script are separate.

Replay uses recorded SSE responses
separated by a line containing `---`, a fresh in-memory database, a fixed
clock and memory-backed files. The example produces six messages. Append
`--fault` to inject a SimFs write failure at the first checkpoint.

## Live operation

Start a local worker or router separately. The router port defaults to
18080. Set `PDXH_ENGINE_PORT` to a direct worker's decimal port for both
the agent and verifier. An invalid override stops the run. Use an exact
model ID from that listener's `/v1/models` response. GPU selection belongs
to the worker. Verify its placement before using these inference examples.

```sh
./pdxh read Qwen3.5-9B-pdx "Find the permission model and summarize its checks."
./pdxh chat gemma-4-12b-it-pdx "Inspect the failing test and propose a fix."
./pdxh dry Qwen3.5-9B-pdx "Stage a fix for the typo in README.md."
```

| Mode | Behavior |
| --- | --- |
| `replay` | Tier 0 simulation with no live transport or shell |
| `read` | Tier 1 with in-memory receipts and no disk spill |
| `run` | One Tier 2 turn with terminal approval |
| `chat` | Tier 2 conversation with a frozen prefix, `/undo` and `/quit` |
| `dry` | Stage in memory and ask before flushing, with shell disabled |
| `socket` | Tier 2 using the same-UID Unix approval listener |
| `headless` | Tier 2 with all approval prompts rejected |
| `host` | Explicit Tier 3 with automatic shell and overwrite approval |

The terminal accepts `once`, `scope` or `reject`. Scope applies to the same
action in this session. In socket mode connect to
`/run/user/$UID/pdxh-approve.sock` while approval is pending. Read the JSON
line containing `scope`, then send one newline-terminated frame such as
`{"decision":"allow_once"}`. Other decisions are `allow_scope` and `reject`.
The listener checks peer credentials and fails closed after 30 seconds.

Set `PDXH_VERBOSE=1` for live reasoning on stderr. Previous reasoning is
excluded from subsequent requests. The Qwen 9B profile disables thinking.
Create `.pdxh/cancel` to interrupt a stream and remove it before resuming.
In chat mode, place a UTF-8 instruction of up to 8192 bytes in
`.pdxh/steer` to interrupt and redirect the current turn. These controls
are checked between SSE events. Allow up to twelve model requests per turn.

## Data and safety boundaries

- Session start reads optional `SOUL.md`, `USER.md`, `AGENTS.md`, the first
  150 lines of `MEMORY.md`, and YAML summaries from `skills/*/SKILL.md`.
  Nested instructions and loaded skill bodies enter the trajectory.
  Starter files are in `templates/`.
- `fs_edit` requires a matching whole-file BLAKE3 stamp from `fs_read`.
  Fuzzy mode allows trimmed whitespace on up to 32 unique whole lines.
  `fs_write` asks before replacing an existing file. Text files are limited
  to 1 MiB. Search uses regex and nested gitignore rules with a traversal
  budget.
- Treat `.pdxh/` as sensitive. The harness creates it with mode 0700.
  Receipts are scrubbed using pattern matching. Large results have a
  middle section removed and the full raw text goes to
  `.pdxh/scratch/<call_id>.log` for ranged reads. Redaction is heuristic.
- `harness_ctl` supports `load_skill` by name, `prune_subtask` by tool-call
  ID, `undo_turn`, and `verify_subagent` with the verification task in
  `name`. The verifier makes one fresh, tool-free request and accepts only
  an explicit Pass. The model checker covers the finite policy and receipt
  classes in `src/gate/model_spec.blood`, separate from OS enforcement.

## Workspace transactions

Mutating sessions, including dry runs and undo, take a nonblocking exclusive
lock on `.pdxh/workspace.lock`. A second writer fails immediately. Use a
local filesystem with working file locks and directory sync.

The disk ledger uses [SQLite WAL](https://www.sqlite.org/wal.html) with
`synchronous=FULL`. Each tool mutation or reversal first records a
`PENDING` intent with the receipt key, path, full BLAKE3 digests and
pre-image. A missing file has a distinct marker. After file publication
and directory sync, a single database transaction commits the intent and
updates its exact receipt. A multi-file turn can commit partially.

On startup the lock holder sweeps stale publication files from the private
`.pdxh/stage/` directory. It checks pending work against current bytes.
Matching new bytes complete the intent. Matching original bytes abort it.
An unrelated version leaves the intent pending and blocks new mutations.
Preserve the file and ledger before resolving that conflict. Restore one of
the recorded versions and reopen the workspace to reconcile.

File opens use [openat2](https://man7.org/linux/man-pages/man2/openat2.2.html)
beneath the pinned root. The harness refuses symlinks, mount crossings,
special files and multiply linked files. It stages replacements using
`O_TMPFILE` and `linkat` where supported, with exclusive named creation
as a fallback. It syncs the staged data before publication. The target's
identity, link count and bytes are checked before atomic rename. New
files use `RENAME_NOREPLACE`. Undo performs the same checks in reverse.
Run `pdxh /undo SESSION [TURN]` in the original workspace. The default
turn is 1.

[Read leases](https://man7.org/linux/man-pages/man2/F_SETLEASE.2const.html)
guard against conflicting write opens. An active writer or a detected
lease break stops publication. If leases are unavailable the harness
relies on descriptor and path metadata from `statx` and byte comparison.
Locks are advisory. A lease protects an inode, and another process can
still replace its name or move its parent between validation and rename.
Use a trusted checkout and avoid concurrent edits to the same paths.

### Optional Git isolation

Run `pdxh --worktree run MODEL "task"` from a trusted Git root. The flag
also supports `chat`, `dry`, `socket`, `headless` and `host`. It requires
`/usr/bin/git`. A detached checkout of HEAD under
`.pdxh/worktrees/<session>` excludes local uncommitted edits. The wrapper
saves its ledger and a binary Git diff in
`.pdxh/results/<session>/changes.patch` and the surrounding directory,
then removes the checkout. Review the patch before applying it. Ignored
untracked files are excluded from the diff. A crash or failed export can
leave a worktree for manual inspection. Git shares repository metadata
and can use repository-local configuration.

## Native shell sandbox

Every `shell_exec`, including in `host` mode, starts a fresh
`pdxh __sandbox_init` process. The internal launcher creates private
user, mount, PID, network, IPC and UTS namespaces, maps the caller to
UID and GID 1000, switches roots and closes inherited descriptors above
stderr. It exposes read-only `/usr`, minimal devices, a fresh read-only
`/proc` and a private 64 MiB `/tmp`. It sets no-new-privileges and a
native x86-64 seccomp allowlist that blocks sockets, namespace changes
and mount operations. A setup failure stops the command.

- `PDXH_SANDBOX_FS=overlay` is the default. [OverlayFS](https://docs.kernel.org/filesystems/overlayfs.html)
  uses a read-only workspace lower layer and a temporary upper layer.
  Write to `/work` for disposable builds. Only file tools persist changes.
  The lower layer can reflect concurrent host edits.
- `PDXH_SANDBOX_FS=memfd` copies regular files through sealed memory
  descriptors one file at a time. This is also the fallback on overlay
  mount errors `EINVAL` or `EPERM`. It omits symlinks and special files.
  The copy has a 64 MiB per-file limit. Both modes use 256 MiB of tmpfs
  space for workspace changes or copies and permit 100 directory levels.
- The initial scan hides `.pdxh*`, `.git`, `.blood`, `.toolchain`, `.aws`,
  `.codex`, `.agents`, `.ssh` and `.env*` at every depth. Overlay mode
  bind-mounts empty mode-0000 masks. Keep other secrets outside the
  tree. Newly appearing paths can race the scan. Git ignore patterns
  only affect search.
- The required 1–600000 ms deadline covers namespace setup and execution.
  A monotonic [pidfd](https://man7.org/linux/man-pages/man2/pidfd_open.2.html)
  supervisor kills namespace PID 1 on expiry. Foreground capture is capped
  at 1 MiB. Background calls discard output and return a supervisor PID
  that confirms launch only. Child limits disable core dumps and set
  2 GiB address space, 512 descriptors, 64 MiB file size and a process
  limit of 1024 per real UID. These limits do not provide an aggregate
  memory or CPU quota.

## Live smoke test

With inference authorized, pass the model ID to `bash scripts/smoke.sh`.
For a dedicated CUDA worker, set `PDXH_ENGINE_PORT` to its actual port
and supply its model ID explicitly. With no arguments or port override,
the script uses the router's Gemma 12B and Qwen 9B aliases in separate
temporary directories. Each must read and edit `value.txt`, run exactly `grep -qx green value.txt`, pass an
isolated verifier and restore the original bytes. The script prints the
temporary paths and leaves their SQLite receipts for inspection.
