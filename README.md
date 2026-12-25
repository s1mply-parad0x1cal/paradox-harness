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
./pdxh doctor
./pdxh replay fixtures/inspect.sse
```

Only the initial package fetch needs GitHub. Offline tests exercise real
PTYs, an ephemeral loopback SSE fixture, Unix sockets, shell commands and
a Clang compile. The PTY tests use private workspace sockets. Use a Linux x86-64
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

### Quick start

Run `./pdxh` in a terminal to choose a local model. Type part of its name
or port to filter, use ↑ and ↓ to move, and press Enter to save the choice
and open chat. Ctrl+R refreshes the list. Ctrl+P opens saved sessions,
even when no model is listed. Esc exits without changing the
default. When the list is empty, start a worker or router and press `r`.

The workspace ledger in `.pdxh/ledger.db` remembers the model ID and port.
The picker marks and preselects the pair with ★ when it is available again.
If it disappears, the picker reports that and waits for a selection.
Explicit `chat MODEL` launches leave the saved default alone.

Discovery only requests `GET /v1/models` on IPv4 loopback. It checks
ports 18080, 8080, 11434 and 1234 plus the saved port. To specify your own
list, set `PDXH_ENGINE_PORTS` to up to eight comma-separated ports.
`PDXH_ENGINE_PORT` takes precedence and restricts discovery to that one
port. Use it to pin a verified GPU worker. A router's catalogue alone
doesn't establish GPU placement. No prompt is sent until you submit one.
With redirected input or output, bare `pdxh` prints the banner and exits.

### Explicit commands

Start a local worker or router separately. The router port defaults to
18080. Set `PDXH_ENGINE_PORT` to a direct worker's decimal port for both
the agent and verifier. To route `/verify` and `harness_ctl(verify_subagent)`
to a separate worker without evicting the primary model's KV cache slot, set
`PDXH_VERIFIER_PORT` (`1..65535`) and optional `PDXH_VERIFIER_MODEL` (exact
model ID on that listener); invalid overrides fail closed at startup and in
`pdxh doctor`. Use an exact model ID from that listener's `/v1/models`
response. GPU selection belongs to the worker. Verify its placement before
using these inference examples.

```sh
./pdxh read Qwen3.5-9B-pdx "Find the permission model and summarize its checks."
./pdxh chat Qwen3.5-9B-pdx
./pdxh -c                                  # Continue most recent workspace chat
./pdxh chat -c Qwen3.5-9B-pdx              # Continue most recent chat with model override
./pdxh -r [SESSION_PREFIX]                 # Interactive session picker (or prefix resume / --plain table)
./pdxh export [SESSION] --format md|jsonl  # Atomic 0600 transcript & telemetry export
./pdxh --plain chat Qwen3.5-9B-pdx "Inspect the failing test and propose a fix."
./pdxh dry Qwen3.5-9B-pdx "Stage a fix for the typo in README.md."
```

| Mode | Behavior |
| --- | --- |
| `replay` | Tier 0 simulation with no live transport or shell |
| `read` | Tier 1 with in-memory receipts and no disk spill |
| `run` | One Tier 2 turn with terminal approval |
| `chat` | Tier 2 conversation with a frozen prefix and optional initial prompt |
| `dry` | Stage in memory and ask before flushing, with shell disabled |
| `socket` | Tier 2 using the same-UID Unix approval listener |
| `headless` | Tier 2 with all approval prompts rejected |
| `host` | Explicit Tier 3 with automatic shell and overwrite approval |

Tier 2 requires approval for every file creation, replacement and edit across
all interfaces. Dry mode requests approval at publication. Line-oriented
approvals accept `once`, `scope` or `reject`. A file scope covers only the
same operation, path and proposal, including before and after stamps.
Shell scopes include the command, timeout and background flag. Model
requests for undo or verification require fresh approval each time.

**Socket protocol change.** In socket mode or interactive chat, connect to
the workspace's `.pdxh/approve.sock` while approval is pending. Read one
complete JSON line containing `workspace`, `session`, `turn`, `call_id`,
`scope`, `preview` and `nonce`. Review the request and echo the exact nonce
in a newline-terminated reply, for example
`{"decision":"allow_once","nonce":"<received nonce>"}`. Other decisions
are `allow_scope` and `reject`. The same-UID listener allows five seconds
per peer and 30 seconds overall. Malformed and mismatched replies are
ignored. Transient accept errors keep the same prompt and nonce without
extending the deadline. A stale socket is reclaimed under the workspace lock.

Set `PDXH_VERBOSE=1` for live reasoning on stderr in line mode. Previous reasoning is
excluded from subsequent requests. The Qwen 9B profile disables thinking.
Create `.pdxh/cancel` to interrupt a stream and remove it before resuming.
In chat mode, place a UTF-8 instruction of up to 8192 bytes in
a mode-0600 `.pdxh/steer` file to interrupt and redirect the current turn. These controls
are checked between SSE events. Interactive chat also checks while waiting
for data and consumes the cancel file. Allow up to twelve model requests per turn.

## Interactive chat

`pdxh chat MODEL [PROMPT]` opens the full-screen interface when both stdin
and stdout are terminals. Use `--plain` to keep the line interface with
`/undo` and `/quit`. Redirecting either stream also selects line mode.
All other CLI modes stay line-oriented. For an isolated checkout, use
`pdxh --worktree chat MODEL`. Workspace setup and WAL reconciliation run
before raw mode. The terminal is restored before the patch path is printed.

The bottom row shows the model and port, tier, sandbox filesystem and
resource profile (`ovl:build`, `ovl:strict`, `memfd:build` or `memfd:strict`),
worktree badge, estimated context use and limit,
the frozen prefix and tool schema hash (`Z0#`), turn (`T`) and count of
successful receipts (`OK`). Page Up and Page Down scroll the transcript.

| Key | Action |
| --- | --- |
| Enter | Submit a prompt or queue it while a turn runs |
| Ctrl+J or Shift+Enter | Insert a newline. Use Ctrl+J if the terminal sends plain Enter for Shift+Enter |
| Up / Down | Recall history or move through picker results |
| `@` | Fuzzy-find a workspace path. Tab or Enter inserts it. The picker uses the bounded, gitignore-aware search walker at startup |
| Esc or Ctrl+C | Cancel an in-flight stream and discard partial tool calls |
| Ctrl+S or Alt+Enter | Interrupt the stream and append the draft as a redirect in the same turn |
| Ctrl+O | Toggle the dim five-line reasoning preview and the one-line time and estimated token badge |

Tier 2 prompts show numbered changes and a BLAKE3 pre-image stamp for
edits, creates and overwrites, or the sandbox command and timeout for shell runs.
Press `y` once, `s` for the same scope, `n` to reject or uppercase `N`
to enter a rejection note and redirect the model. The first keyboard or
same-UID socket decision wins. If the socket is unavailable the keyboard
still works. An unanswered prompt rejects after 30 seconds.

| Command | Action |
| --- | --- |
| `/sessions`, `/history` or `/resume [prefix]` | Browse and filter saved conversations or resume by unique session ID prefix |
| `/rename [title]` or `/title <text>` | Override the auto-derived 64-character session title |
| `/fork [title]` | Start an independent branch at the current checkpoint |
| `/rewind <turn> [--note "..."]` | Reverse post-`<turn>` committed WAL edits, fork at `<turn>`, and append a scrubbed Zone 1 rewind summary |
| `/export [md\|jsonl\|json] [path]` | Atomically write (`0600`) a scrubbed Markdown report or NDJSON event log with diffs, stamps and telemetry |
| `/delete` | Confirm deletion of the active chat, then start an empty chat |
| `/new` | Start an empty chat with the same model and a newly assembled prefix |
| `/model [id\|list]` | Open the picker (or list advertised context windows in `--plain`), or switch models live in-session while keeping Zone 0 byte-identical |
| `!!<command>` | Run `<command>` immediately inside `__sandbox_init` and show exit code, elapsed ms and scrubbed output without touching `messages` or KV cache |
| `!<command>` | Run `<command>` inside `__sandbox_init`, scrub/truncate via `post_execute`, record an operator receipt, and stage for the next user prompt |
| `/pending [clear]` | Inspect or clear staged `!<command>` blocks (`[+N staged !cmd]` appears in the status bar while staged) |
| `/undo [turn]` | Reverse the specified turn or the current turn after checking the committed bytes |
| `/diff` | Show net committed changes and, in dry mode, a separate staged diff. Approve or reject only the staged edits |
| `/discard` | Drop remaining dry-mode edits without changing already published files |
| `/tier read\|dry\|chat\|host` | Change permissions and clear remembered approvals. Host auto-approves writes and sandboxed commands |
| `/think on\|off\|verifier` | Request reasoning for all calls, no calls or just the verifier |
| `/skill NAME` | Append a discovered skill body without rebuilding the prefix |
| `/verify [TASK]` | Send one isolated tool-free request via `PDXH_VERIFIER_PORT`/`PDXH_VERIFIER_MODEL` without overwriting the primary `u.prompt` anchor |
| `/context` | Inspect the prompt estimate by category, the reserve and total savings |
| `/context history` | List compaction checkpoints and the first changed message |
| `/compact preview` | List eligible tool results and estimated savings without applying changes |
| `/compact` | Replace eligible outputs with markers in future requests while keeping the transcript |
| `/budget` | Show the effective worker capacity, generation allowance and pressure thresholds |
| `/stats` | Inspect the last chat request’s usage, cache hits, timings and active sandbox/cache profile |
| `/cache [status\|clean]` | Inspect `.pdxh/build-cache/` usage vs quota or wipe cached build artifacts |
| `/doctor` | Run local VFS, sandbox, ledger, cache, tool and endpoint diagnostics |
| `/clear` | Clear the display history and retain the conversation |
| `/help`, `/quit` | List commands or leave the session |

Switching to another model or port starts a fresh session. Previous messages,
queued prompts, approval scopes and host privileges stay behind. Read-only
and dry restrictions carry over. Review pending edits before switching.

Dry mode disables shell execution and keeps staged bytes in memory until
`/diff` succeeds. If you stage another edit to a committed file, the
committed section shows the session's changes on disk and the staged
section shows what the flush would change. Rejecting the flush leaves
those edits staged. Pending edits block tier changes. Quitting discards
unflushed changes. Switching to `read` restricts tools within the current
chat session, which retains its disk ledger. Use the standalone `read`
mode for an in-memory ledger.

## Context management

On the first submitted prompt, live modes query `/v1/models` on the chosen
loopback port. For the exact model ID, the smaller of `context_length` and
`max_model_len` wins, up to 262,144 tokens. New sessions default to 32,768
when the worker gives no limit. A resumed session retains its last known
settings until the next probe. The picker, resume and inspection commands
do not send inference requests.

| Environment setting | Behavior |
| --- | --- |
| `PDXH_CONTEXT_LIMIT` | Set a session cap of 2,048–262,144 tokens. A smaller advertised capacity always wins. |
| `PDXH_MAX_TOKENS` | Request 64–16,384 output tokens including reasoning. Defaults to 1,024 or 2,048 with `/think on`. |
| `PDXH_CONTEXT_PRESSURE` | Three increasing integer percentages from 10 through 100, default `70,85,95` for warning, automatic compaction and request ceiling. |

The status bar shows the estimated input size and input occupancy percentage.
Pressure also counts a follow-up reserve (one sixteenth of capacity, at most
512 tokens) and planned generation (up to a quarter of capacity for this
calculation). Generation shrinks to fit the ceiling. If fewer than 64 tokens
remain for output, the harness stops before sending the request. In chat,
shorten the prompt, use `/compact`, or start a new session. A stopped tool
round keeps its receipts. Review `/diff` before continuing.

The worker reports counts after generation via streaming usage frames.
An unchanged request prefix uses the measured prompt count plus estimates
for new messages. Across compactions before the next usage frame, accounting
retains that anchor minus conservative reduction credit bounded to the frozen
prefix floor. After a thinking-policy change or without worker usage, it
falls back to a weighted UTF-8 byte estimate that includes schemas and
message framing. This estimate can differ from the model tokenizer.
Category totals and compaction savings are always local estimates. Cache
hits come from the worker; single-checkpoint workers reset `cached_tokens`
to `0` on the first request after prompt shrinkage or an isolated `/verify`
request. First-delta and decode timings are measured at the client. Missing
counts and server prefill speed show as unknown.

### What compaction keeps

Compaction requires a completed turn and a successful, matching receipt.
It keeps user and steering messages, assistant calls, tool IDs, file stamps,
skills, nested rules, unsuccessful results and pending work. Compacted file
markers retain their historical stamp text, while `/undo` invalidates
rolled-back receipts in the ledger. Automatic compaction looks for the
shortest suffix that can bring pressure back toward the warning threshold. Within that suffix it favors duplicate
reads, searches, shell results and superseded diffs. Manual compaction
considers all eligible history. A model request to prune an ambiguous
call ID is declined. The frozen system text and tool schemas never change.
Cache reuse beyond the earliest changed message depends on the worker.

The version 2 SQLite chat snapshot atomically stores the full conversation
and a list of projection checkpoints with policy version, receipt keys,
omitted message offsets, original message count, estimated before/after
counts and BLAKE3 checksums. All other offsets are retained. Resume and
fork validate and reproduce the projection. A fork inherits no authority
over parent receipts. Exports still use the scrubbed durable transcript.
Version 1 sessions upgrade on save. Content already pruned by an older
release cannot be recovered. Compaction saves request space, not disk space.

## Session history and resume

Interactive chat saves the first submitted prompt and each subsequent
turn in the current workspace's `.pdxh/ledger.db`. Empty chats and
line-oriented sessions stay out of the picker. Existing ledgers are
upgraded on open. Older receipt-only sessions retain their undo data.

```sh
./pdxh -c                                        # Continue most recent non-archived chat
./pdxh chat -c [MODEL]                           # Continue most recent chat (with optional model override)
./pdxh -r [SESSION_PREFIX]                       # Open TUI selector on TTY, or --plain table / prefix resume
./pdxh sessions                                  # List recent sessions, parent fork tags, token estimates and titles
./pdxh resume [SESSION_PREFIX]                   # Open history picker or one saved chat in a terminal
./pdxh export [SESSION] [--format md|jsonl] [--out PATH]
```

First prompts automatically derive a scrubbed, ANSI-stripped single-line
title of up to 64 characters (overridable via `/title <text>` or `/rename`).
Existing `v0.5.2`–`v0.7.0` SQLite ledgers upgrade additively inside an atomic
`BEGIN IMMEDIATE` transaction on open.

`/rewind <turn> [--note "..."]` validates the full reverse chain of committed
file edits in turns `> <turn>` against current disk bytes before touching any
file. If an external edit altered a post-`<turn>` target, rewind aborts
without mutating disk or branching. Otherwise it reverses those mutations via
the WAL undo engine, creates a verified fork anchored at `<turn>`, and appends
a deterministic Zone 1 `[rewind summary from turns M..N]` listing reverted
paths, failed/rejected calls and any scrubbed `--note`.

Exports default to `.pdxh/exports/<session>.<ext>` (`0600`, atomic create-only
publication) in Markdown (`md`) or NDJSON (`jsonl`), including session/fork
metadata, scrubbed messages, unified edit diffs, BLAKE3 receipt stamps,
compaction/rewind markers, and primary + split-verifier token/latency stats.

The picker shows up to 500 conversations, newest first, with UTC time,
turn count and a title from the first prompt. Type to filter by title,
model, port or ID. Use ↑ and ↓ to select, Enter to resume and Esc to
cancel. An exclamation mark flags an interrupted turn. Page Up scrolls
the restored transcript and Up recalls previous prompts.

### Manage saved chats

In the history picker, filter and highlight a row. Ctrl+N opens the
title editor, Ctrl+F opens a new fork, Ctrl+E exports Markdown and
Ctrl+X asks for deletion. These actions work from `pdxh resume` without
model discovery. They send no prompts. Esc cancels an editor or
confirmation. Titles must fit on one line in 128 UTF-8 bytes. The
first prompt stays unchanged when the title changes.

A fork copies the conversation, frozen prefix, model, port and turn
numbers. Its next prompt continues at the next turn. Both chats share
workspace files. Only new tool calls in the fork contribute to its
receipt count, `/diff` and `/undo`. Read fresh stamps before editing.
Resolve staged changes before switching chats, forking or deleting.

To delete, type `delete` and press Enter in the confirmation prompt.
This removes the saved chat from history and resume. Workspace files,
forks, exports, receipts, scratch data and rollback records remain.
Keep the session ID for `pdxh /undo SESSION_ID TURN`. Deletion does
not securely erase SQLite pages, WAL files or backups.

Exports go to a new owner-only file under `.pdxh/exports/`. The TUI
shows the path. Markdown and JSON contain chat metadata and scrubbed
user, assistant and tool messages. They omit the system prefix, tool
arguments and private reasoning. Loaded skills and file contents can
appear in messages. Review exports before sharing, since credential
filtering is heuristic.

### Resume behavior

Resume restores the original model and loopback port, exact frozen
prefix and tool schemas, messages, skill catalogue, nested instruction
tracking, thinking policy and turn numbers. Use `/new` to pick up changes
to startup files. A conflicting `PDXH_ENGINE_PORT` or
`PDXH_ENGINE_PORTS` blocks resume. Check worker placement before sending
another prompt, especially if the port has been reused.

The first checkpoint and turn number are written together before the
request. Checkpoints include complete exchanges and exclude streaming
reasoning and partial calls. Opening a session sends no prompts and
executes no tools. After an interruption, inspect `/diff` and the ledger
before continuing. A tool may have committed after the last checkpoint.
`/undo TURN` still checks the original receipts and current file bytes.

Approval scopes, host privileges, queued text and unflushed overlays
never transfer to a resumed session. Read-only and dry restrictions
carry over. Review staged edits before switching sessions. The
`--worktree` wrapper archives the isolated ledger with its patch. The
parent workspace has its own history.

**Treat the ledger and its WAL as sensitive.** Checkpoints are local
and unencrypted. They include startup documents, prompts, replies, tool
arguments and scrubbed tool results. The title is scrubbed separately.
`/clear` only clears the visible log. It does not erase saved data.

## Data and safety boundaries

- Session start reads optional `SOUL.md`, `USER.md`, `AGENTS.md`, the first
  150 lines of `MEMORY.md`, and YAML summaries from `skills/*/SKILL.md`.
  Startup files are scrubbed and bounded. New chats pin skill content
  hashes. Start a new chat to load a changed skill or an unpinned skill
  from an older checkpoint. Nested instructions and loaded skill bodies
  enter the trajectory.
  Starter files are in `templates/`.
- `fs_edit` requires the latest whole-file BLAKE3 stamp from a read or edit.
  Fuzzy mode allows trimmed whitespace on up to 32 unique whole lines.
  Tier 2 also reviews new files. Text files are limited
  to 1 MiB. Search uses regex and nested gitignore rules with a traversal
  budget.
- Treat `.pdxh/` as sensitive. The harness creates it with mode 0700.
  Receipts are scrubbed using pattern matching. Large results have a
  middle section removed. The full scrubbed text goes to
  `.pdxh/scratch/<session-hash>-<turn>-<call_id>.log` for same-session
  ranged reads. Redaction is heuristic. Older scratch files may contain
  unsanitized data and are no longer readable through the tool.
- `git_inspect` provides read-only `status`, `diff` (unstaged, `staged` or
  revision/range `rev` with optional `path`), `log` (`limit` `1..50`,
  default `10`), `show` (single commit) and `blame` (`path` with `start_line`
  through `end_line`, up to 250 lines) across Tiers 1–3 without unmasking
  `.git` in `shell_exec` or file tools. It executes `/usr/bin/git` directly
  via `execve` inside a read-only namespace sandbox with `.pdxh` and secret
  paths masked `0000`, `close_range(3, ~0U, 0)`, seccomp, disabled hooks,
  external diffs, credential helpers and network protocols, leading-dash
  flag rejection and `--` path separation. All outputs pass through secret
  scrubbing and receipt recording, with zero disk spill in `read` mode and
  hermetic refusal in `replay` mode.
- `harness_ctl` supports `load_skill` by name, `prune_subtask` by tool-call
  ID, `undo_turn`, and `verify_subagent` with the verification task in
  `name`. Verification uses current-turn database receipts, independent
  of chat pruning. Missing, unsuccessful, staged or excessive evidence
  returns Hold. The verifier makes one tool-free request and accepts
  only an explicit Pass. The model checker covers the finite policy and receipt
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
updates its exact receipt. A non-dry preflight failure abandons the
unjournaled receipt. A rejected rename aborts the intent even when another
writer created identical bytes. If the rename succeeded but a later step
failed, recovery must verify the new state and sync the parent before
granting undo rights. Uncertain or unreadable results stay pending.

A multi-file flush or undo can finish partially. Inspect the receipts and
retry the remaining work. Repeated dry edits coalesce against the original
disk bytes and belong to the last staging turn.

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
and can use repository-local configuration. The wrapper refuses filter
drivers before checkout and export. Keep the checkout and Git configuration
under your control throughout the run.

## Native shell sandbox

Every `shell_exec`, including in `host` mode, starts a fresh
`pdxh __sandbox_init` process. The internal launcher creates private
user, mount, PID, network, IPC and UTS namespaces, maps the caller to
UID and GID 1000, switches roots and closes inherited descriptors above
stderr. It exposes read-only `/usr`, minimal devices, a fresh read-only
`/proc` and a private `/tmp` (256 MiB in `build`, 64 MiB in `strict`). It sets no-new-privileges and a
native x86-64 seccomp allowlist that blocks sockets, namespace changes
and mount operations. The launcher rejects terminal standard descriptors,
blocks ioctl and prevents clearing the parent-death signal. A setup
failure stops the command.

- `PDXH_SANDBOX_FS=overlay` is the default. [OverlayFS](https://docs.kernel.org/filesystems/overlayfs.html)
  uses a read-only workspace lower layer and a temporary upper layer.
  Write to `/work` for disposable builds. Only file tools persist changes.
  The lower layer can reflect concurrent host edits.
- `PDXH_SANDBOX_FS=memfd` copies regular files through sealed memory
  descriptors one file at a time. This is also the fallback on overlay
  mount errors `EINVAL` or `EPERM`. It omits symlinks and special files.
  The copy has a 64 MiB per-file limit and permits 100 directory levels.
- `PDXH_SANDBOX_PROFILE=build|strict` defaults to `build` (`RLIMIT_CORE=0`,
  `RLIMIT_AS=16 GiB`, `RLIMIT_FSIZE=512 MiB`, `RLIMIT_NOFILE=2048`,
  `RLIMIT_NPROC=1024`, 256 MiB `/tmp` and 512 MiB workspace scratch tmpfs).
  `strict` enforces the compact 2 GiB address-space, 64 MiB file-size, 512
  descriptor, 64 MiB `/tmp` and 256 MiB workspace scratch profile. Both
  profiles keep the full x86-64 BPF seccomp syscall allowlist.
- `PDXH_BUILD_CACHE=on|off` (default `on` for disk-backed `shell_exec` runs)
  maintains an isolated `0700` `.pdxh/build-cache/{xdg,blood,target}` tree
  while keeping `/work/.pdxh` masked `0000`. The sandbox bind-mounts
  `/cache/xdg` (`XDG_CACHE_HOME`), `/cache/target` (`CARGO_TARGET_DIR`) and,
  in OverlayFS mode, `/work/.blood` (`MS_NOSUID | MS_NODEV`) without
  touching host `./.blood/`. Pre-launch checks enforce `PDXH_CACHE_MAX_MIB`
  (default `2048`). Manage the cache via `./pdxh cache [status|clean]` or
  `/cache [status|clean]` (`clean` acquires `workspace.lock`).
- When `<workspace>/.toolchain` is a real non-symlink directory and
  `PDXH_MASK_TOOLCHAIN` is `0` (default), `__sandbox_init` mounts
  `/work/.toolchain` read-only (`MS_RDONLY | MS_NOSUID | MS_NODEV`),
  prepends `/work/.toolchain` to `PATH` and sets `BLOOD_CC=/usr/bin/clang`
  when available. `.toolchain` remains blocked in `fs_read`, `fs_edit` and
  `fs_write` and excluded from `code_search` and `@` file discovery. Set
  `PDXH_MASK_TOOLCHAIN=1` to hide it inside `shell_exec`.
- The initial scan hides `.pdxh*`, `.git`, `.blood` (unless overlaid by
  `.pdxh/build-cache/blood`), `.toolchain` (when `PDXH_MASK_TOOLCHAIN=1`),
  `.aws`, `.codex`, `.agents`, `.ssh`, `.env*`, common credential files and
  stores, `.gitattributes` and `.gitmodules` at every depth, ignoring case.
  Overlay mode bind-mounts empty mode-0000 masks. Keep other secrets outside
  the tree. Newly appearing paths can race the scan. Git ignore patterns
  only affect search.
- The required 1–600000 ms deadline covers namespace setup and execution.
  A monotonic [pidfd](https://man7.org/linux/man-pages/man2/pidfd_open.2.html)
  supervisor kills namespace PID 1 on expiry. Foreground capture is capped
  at 1 MiB. Background calls discard output and return a supervisor PID
  with status 202. This indicates dispatch only, never a verified successful
  exit. Per-process limits do not provide an aggregate memory or CPU quota.

## Diagnostics (`pdxh doctor`)

Run `./pdxh doctor [--json] [--require-engine]` (or `/doctor` in chat) to
verify `openat2`, `renameat2(RENAME_NOREPLACE)`, `F_SETLEASE`, `flock`,
`close_range`, `pidfd_open`, a live `__sandbox_init` `CLONE_NEWUSER` /
OverlayFS `userxattr` / BPF seccomp probe, `.pdxh` `0700` permissions,
SQLite WAL health and pending intents, build-cache quota, local tools and a
250 ms `/v1/models` probe. Offline workers report `WARN` (exit `0`) by
default, or `FAIL` (exit `1`) with `--require-engine`.

## Live smoke test

With inference authorized, pass the model ID to `bash scripts/smoke.sh`.
For a dedicated CUDA worker, set `PDXH_ENGINE_PORT` to its actual port
and supply its model ID explicitly. With no arguments or port override,
the script uses the router's Gemma 12B and Qwen 9B aliases in separate
temporary directories. Each must read and edit `value.txt`, run exactly `grep -qx green value.txt`, pass an
isolated verifier and restore the original bytes. The script prints the
temporary paths and leaves their SQLite receipts for inspection.
