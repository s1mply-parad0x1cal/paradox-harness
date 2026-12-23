# paradox-harness (`pdxh`)

A local Blood agent harness for the OpenAI-compatible streaming endpoint of
`paradox-engine`. The current working directory is the workspace. Run the
binary from a trusted project directory. Inference goes only to
`http://127.0.0.1:18080/v1/chat/completions` with literal address lookup,
no redirects and the `http.TlsNone` provider.

## Build and offline tests

Use [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19)
and its adjacent `std-store/`. Tested on Linux x86-64 with Clang and LLD
23.1.7. From this repository, use an installed compiler or unpack the
release into `.toolchain/`.

```sh
if [ -x .toolchain/blood ]; then export PATH="$PWD/.toolchain:$PATH"; fi
export BLOOD_CC="$(command -v clang)"
export XDG_CACHE_HOME="$PWD/.blood/cache"
blood pkg fetch
blood check
blood test --engine native
blood lint src tests
blood build -o ./pdxh
./pdxh replay fixtures/inspect.sse
```

Only the initial package fetch needs GitHub. Native tests use a local Unix
socket pair and exercise the real shell sandbox. They require Linux with
unprivileged user namespaces enabled, a merged `/usr`, and
[`bwrap`](https://manpages.debian.org/unstable/bubblewrap/bwrap.1.en.html)
(tested with 0.13.1), util-linux `prlimit` and GNU `timeout` under `/usr/bin`.
They never contact an inference server. Replay uses recorded SSE responses
separated by a line containing `---`, a fresh in-memory database, a fixed
clock and memory-backed files. The example produces six messages. Append
`--fault` to inject a SimFs write failure at the first checkpoint.

## Live operation

Start the local router separately. Use an exact model ID from its
`/v1/models` response. These examples start inference.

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
- Live filesystem operations start from an open workspace directory.
  Each descent uses a directory descriptor and refuses symlinks, parent
  traversal and device changes. File opens require a regular file with
  one link. Commit and undo compare the current bytes with the ledger,
  recheck parent and file identities, and publish from the same directory.
  New files use exclusive creation. Replacements use atomic rename.
- Use an isolated workspace without concurrent writers or bind mounts.
  The final identity check and rename or unlink are separate operations.
  A process with write access can still move an open directory or swap a
  name in that interval. Same-device bind mounts can also expose other data.
- `.pdxh/ledger.db` stores sessions, turns, receipts and file pre-images.
  Run `pdxh /undo SESSION [TURN]` from the same workspace. The default
  turn is 1. Undo checks the current contents and reverses committed file
  edits in reverse order. It cannot reverse shell side effects. Disk and
  database writes do not form one crash-atomic transaction.
- Treat `.pdxh/` as sensitive. The harness creates it with mode 0700.
  Receipts are scrubbed using pattern matching. Large results have a
  middle section removed and the full raw text goes to
  `.pdxh/scratch/<call_id>.log` for ranged reads. Redaction is heuristic.
- Foreground and background `shell_exec` calls require Bubblewrap, including
  in `host` mode. Sandbox setup failure never falls back to a host shell.
  Commands start in read-only `/work` with read-only `/usr`, a private
  64 MiB `/tmp`, minimal `/dev`, separate PID and network namespaces,
  dropped capabilities and a fixed environment. Use the file tools for edits.
  The sandbox masks top-level `.pdxh`, `.git`, `.blood`, `.toolchain`,
  `.aws`, `.codex` and `.agents`. Keep secrets and host Unix sockets
  out of the visible tree. Read-only mounts still permit reading files
  and connecting to exposed sockets.
- The shell deadline is required and ranges from 1 to 600000 ms. Foreground
  commands use a process group and a 1 MiB output cap. Background jobs
  use GNU timeout, discard output and return a supervisor PID. The PID
  confirms launch only. `prlimit` disables core dumps and limits address
  space, open files, file size and process count.
- `harness_ctl` supports `load_skill` by name, `prune_subtask` by tool-call
  ID, `undo_turn`, and `verify_subagent` with the verification task in
  `name`. The verifier makes one fresh, tool-free request and accepts only
  an explicit Pass. The model checker covers the finite policy and receipt
  classes in `src/gate/model_spec.blood`, separate from OS enforcement.

## Live smoke test

With inference authorized, run `bash scripts/smoke.sh` from this repository.
It uses separate temporary directories for Gemma 12B and Qwen 9B. Each must
read and edit `value.txt`, run exactly `grep -qx green value.txt`, pass an
isolated verifier and restore the original bytes. The script prints the
temporary paths and leaves their SQLite receipts for inspection.
