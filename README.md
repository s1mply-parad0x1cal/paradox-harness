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

Only the initial package fetch needs GitHub. Tests use a local Unix socket
pair and bounded shell subprocesses. They require those OS permissions and
never contact an inference server. Replay uses recorded SSE responses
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
  budget. Symlinks and parent traversal are rejected. Concurrent directory
  replacement can race path checks. Use a trusted, isolated workspace.
- `.pdxh/ledger.db` stores sessions, turns, receipts and file pre-images.
  Run `pdxh /undo SESSION [TURN]` from the same workspace. The default
  turn is 1. Undo checks the current contents and reverses committed file
  edits in reverse order. It cannot reverse shell side effects. Disk and
  database writes do not form one crash-atomic transaction.
- Treat `.pdxh/` as sensitive. The harness creates it with mode 0700.
  Receipts are scrubbed using pattern matching. Large results have a
  middle section removed and the full raw text goes to
  `.pdxh/scratch/<call_id>.log` for ranged reads. Redaction is heuristic.
- Shell approval grants an actual host shell. It can access files outside
  the workspace and the network. Foreground commands use a process group,
  a required 1–600000 ms deadline and a 1 MiB output cap. Background jobs
  use GNU timeout, discard output and return a PID. The PID confirms launch
  only. Run untrusted workloads inside an OS sandbox.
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
