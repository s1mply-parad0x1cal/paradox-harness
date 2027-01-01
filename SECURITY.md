# Security Policy & Threat Model

`paradox-harness` (`pdxh`) is a local-first coding agent harness for Linux x86-64. It mediates
between an untrusted language model served on `127.0.0.1` and a local source checkout using Linux
kernel namespaces, `openat2` descriptor pinning, SQLite WAL mutation journals, and explicit
operator approval gates.

## Supported Versions

| Version | Toolchain | Security Support |
| --- | --- | --- |
| `main` | Blood `0.0.29` | Supported |
| `1.1.1` | Blood `0.0.28` | Supported |
| `1.0.x` / `1.1.0` | Blood `0.0.26` | Supported |
| `0.9.x` | Blood `0.0.22`–`0.0.26` | Supported |
| `<= 0.8.x` | Blood `0.0.19` | Superseded — upgrade in place via `scripts/install.sh` |

---

## Threat Model

### Trust Assumptions
- **Trusted:** The Linux x86-64 kernel (`>= 5.9`), the local human operator at the controlling TTY
  (or same-UID holder of `.pdxh/approve.sock`), and the local inference server process listening on
  `127.0.0.1:<port>`.
- **Untrusted:** Model completions, tool-call arguments, reasoning traces, repository file contents
  (prompt injection in source comments, `AGENTS.md`, `SKILL.md`, Git commit messages, or diffs),
  and child process stdout/stderr.

### Defense-in-Depth Controls

1. **Loopback-Only Transport (`http.TlsNone` by Design)**
   - `pdxh` connects exclusively to literal `http://127.0.0.1:<port>/v1/...` endpoints with
     `http.LiteralLookup`, DNS resolution disabled, HTTP redirects disabled, and `http.TlsNone`.
   - **Why `http.TlsNone` is enforced:** Blood `0.0.29` is pre-alpha software whose standard-library
     cryptography (`std.crypto`, `std.hash.blake3`) and userspace TLS stack (`pkg/tls`,
     `pkg/tls/io`, `pkg/http/tls`) are explicitly **unaudited** and not intended for production
     network security. Restricting transport to `127.0.0.1` eliminates network-level adversaries
     without relying on an unaudited TLS implementation. If you bridge a remote worker onto
     loopback, terminate TLS or authenticate transport outside `pdxh` using audited tools (`ssh -L`,
     WireGuard, Caddy, nginx, or HAProxy).

2. **Pinned VFS & Transactional File Publication (`src/ffi/pinned_vfs.blood`, `src/ffi/staged_publish.blood`)**
   - Every workspace file access resolves beneath a pinned root `DirFd` via
     `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS)`. Symlinks, mount-point crossings (`st_dev`
     mismatch), special files, and multiply linked regular files (`st_nlink != 1`) are rejected.
   - File mutations acquire kernel read leases (`F_SETLEASE` with `SIGURG` break detection, falling
     back to `statx` + BLAKE3 byte verification where leases are unsupported), stage bytes into
     mode-`0600` `.pdxh/stage/` descriptors (`O_TMPFILE` + `linkat` or `O_CREAT | O_EXCL`), `fsync`
     data, verify target inode identity, publish via `renameat2` (`RENAME_NOREPLACE` for new files
     and exports), and `fsync` parent directories.
   - Every mutation or rollback writes a `PENDING` SQLite WAL (`synchronous=FULL`) intent before
     touching disk, enabling deterministic crash reconciliation and verified `/undo` / `/rewind`.

3. **Zero-Dependency Linux Namespace & BPF `seccomp` Sandbox**
   - Every `shell_exec` and operator `!cmd` / `!!cmd` spawns a fresh `pdxh __sandbox_init`
     supervisor creating private `CLONE_NEWUSER`, `CLONE_NEWNS`, `CLONE_NEWPID`, `CLONE_NEWNET`,
     `CLONE_NEWIPC`, and `CLONE_NEWUTS` namespaces, `pivot_root`ing into a minimal rootfs with
     read-only `/usr`, private `/tmp`, OverlayFS `userxattr` (or sealed `memfd` copy fallback), and
     `0000` masks over `.pdxh*`, `.git`, `.env*`, `.ssh`, `.aws`, `.codex`, `.agents`,
     `.gitattributes`, `.gitmodules`, and common credential files.
   - `git_inspect` executes `/usr/bin/git` directly via `execve` inside `__git_sandbox` (a separate
     read-only mount/PID/network namespace) with hooks, external diff drivers, textconv, fsmonitor,
     credential helpers, and all network protocols (`protocol.allow=never`) hard-disabled, leading
     `-` revision tokens rejected, and workspace paths separated after `--`.
   - Both sandboxes enforce `close_range(3, ~0U, 0)`, `PR_SET_PDEATHSIG(SIGKILL)` paired with a
     monotonic `pidfd` deadline supervisor, `PR_SET_NO_NEW_PRIVS`, `rlimit` bounds (`build` or
     `strict`), and a native x86-64 BPF `seccomp` syscall allowlist blocking `socket`, `mount`,
     `umount2`, `pivot_root`, `unshare`, `setns`, `ptrace`, `ioctl`, and `PR_SET_PDEATHSIG` resets.

4. **Model-Checked Authorization Gate & Approval Hardening**
   - Every tool call passes through `pre_execute` (`src/gate/policy.blood`, exhaustively checked
     with `pkg/verify` in `src/gate/model_spec.blood`) and `post_execute`.
   - Tier 2 requires explicit operator approval for every file creation, overwrite, edit, shell
     command, undo, and verification call. Interactive prompts flush buffered terminal input before
     arming confirmation keys; `.pdxh/approve.sock` enforces `SO_PEERCRED` same-UID verification,
     workspace metadata binding, cryptographic per-prompt nonces, and a 30-second fail-closed
     deadline.

5. **Secret Scrubbing & Terminal Injection Hygiene**
   - Tool outputs, startup files, titles, compaction markers, verifier evidence, and exports pass
     through heuristic credential and multiline PEM private-key redaction (`src/tools/scrub.blood`,
     `src/tools/output.blood`)
     before entering context or `.pdxh/scratch/` / `.pdxh/exports/` (`0600` create-only).
   - All terminal rendering and plain-text outputs strip ANSI/OSC/DCS/control sequences derived
     from model text, tool outputs, or workspace filenames.

---

## Out-of-Scope & Known Residual Boundaries

`pdxh` hardens local agent workflows against model misbehavior and prompt injection; it is **not**
a multi-tenant container runtime for executing untrusted repositories alongside hostile local
processes running under the same Linux UID:

1. **Same-UID Concurrent Filesystem Races:** `flock` and `F_SETLEASE` are advisory. A `F_SETLEASE`
   read lease guards an opened inode against concurrent write opens, but another host process
   running concurrently in the same checkout can rename parent directories or replace directory
   entries in the narrow window between descriptor validation and `renameat2`. Similarly, OverlayFS
   lower layers reflect concurrent host writes, and newly created secret files can race the initial
   directory mask walk. Run `pdxh` in a dedicated checkout (or `--worktree`) without competing
   writers.
2. **Heuristic Credential Detection:** Pattern-based scrubbing catches common API tokens, bearer
   headers, URL credentials, and PEM private keys, but cannot guarantee detection of arbitrary
   custom secret formats. Keep live production secrets outside the workspace tree.
3. **Unaudited Pre-Alpha Hash Primitives:** `std.hash.blake3` in Blood `0.0.29` is used for local
   edit-stamp concurrency checks (`b3-...`), WAL pre-image comparison, and snapshot checksums—not
   for adversarial cryptographic signatures or authentication.
4. **Per-Process `rlimit` vs. Aggregate Cgroups:** `RLIMIT_AS`, `RLIMIT_FSIZE`, `RLIMIT_NOFILE`,
   and `RLIMIT_NPROC` bound individual processes inside `__sandbox_init` under a wall-clock `pidfd`
   timeout, rather than enforcing an aggregate cgroup v2 memory or CPU quota across process trees.
5. **Repository-Local `.git/config` in `--worktree`:** `--worktree` refuses configured Git filter
   drivers and `core.worktree` overrides before checkout and patch export, but still invokes host
   `/usr/bin/git` against the repository's `.git` directory. Only run `--worktree` on repositories
   whose `.git/config` you control.

---

## Reporting a Vulnerability

**Please do not report security vulnerabilities in public GitHub issues, discussions, or pull
requests.**

Use **GitHub Private Vulnerability Reporting** (`Security` tab -> `Report a vulnerability`) on this
repository and include:
1. Affected `pdxh` version/commit and Linux distribution + kernel version (`uname -a`).
2. Output of `./pdxh doctor --json` (with any private paths redacted).
3. Minimal offline reproduction steps demonstrating the boundary bypass or corruption path.

We aim to acknowledge reports within **72 hours**, validate impact and root cause offline, and
coordinate a tagged fix release and advisory credit prior to public disclosure.
