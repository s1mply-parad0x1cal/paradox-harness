# Kernel FFI, Pinned VFS & Sandbox Rules (`src/ffi/`)

This subtree holds all `allow_ffi` / raw POSIX and Linux syscall bindings for `pdxh`. Keep unsafe
and syscall-level code strictly inside `src/ffi/` (`pinned_vfs.blood`, `staged_publish.blood`,
`sandbox_seccomp.blood`, `sandbox_mounts.blood`, `sandbox_init.blood`, `git_sandbox.blood`,
`socket_approval.blood`, `build_cache.blood`, `doctor_host.blood`, `host_fs.blood`); core logic,
policy gates, context control, and tools must remain safe Blood.

## Pinned VFS & Atomic Publication

- Resolve every workspace open beneath a pinned root `DirFd` using
  `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV)`. Never fall back to
  string-joined host paths.
- Reject symlinks, mount-point crossings (`RESOLVE_NO_XDEV` plus directory `st_dev` validation),
  special files, and multiply linked regular files (`st_nlink != 1`).
- Stage file writes in `0700` `.pdxh/stage/` (`0600` files via `O_TMPFILE` + `linkat` or
  `O_CREAT | O_EXCL`), `fsync` file contents, verify target identity under `F_SETLEASE` (falling
  back to `statx` + BLAKE3 byte verification when leases are unsupported), publish via `renameat2`
  (`RENAME_NOREPLACE` for creates and exports), and `fsync` parent directories.
- Enforce `0700` mode on `.pdxh/` and keep host XDG/trust/prompt reads strictly `O_NOFOLLOW` on
  regular files with bounded byte limits.

## Sandbox Launchers (`__sandbox_init` & `__git_sandbox`)

- **Fail Closed:** Never fall back to an unsandboxed host shell when namespace, mount, `pivot_root`,
  `rlimit`, or `seccomp` setup fails.
- **Process & FD Hygiene:** Refuse TTY stdio (`0..2`), isolate via `CLONE_NEWPID` (PID 1 reaps all
  descendants including ones calling `setsid()`), call `close_range(3, ~0U, 0)` before `execve` so
  parent FDs, locks, and TTY descriptors cannot leak into child processes, and pair
  `PR_SET_PDEATHSIG(SIGKILL)` with the parent's monotonic `pidfd` deadline supervisor.
- **Rootfs & Secret Masking:** Mount `/usr` read-only (and `/etc/alternatives` read-only only when
  it exists as a real host directory, leaving the rest of `/etc` unmounted). Bind `0000` masks over
  `.pdxh*`, `.git`, `.ssh`, `.aws`, `.env*`, `.codex`, `.agents`, `.gitattributes`, `.gitmodules`,
  and credential files before `pivot_root`.
- **Privilege & Syscall Lockout:** Set `PR_SET_NO_NEW_PRIVS` and install the native x86-64 BPF
  `seccomp` allowlist blocking `socket`, `mount`, `umount2`, `pivot_root`, `unshare`, `setns`,
  `ptrace`, `ioctl`, and `PR_SET_PDEATHSIG` resets.

## Unix Domain Sockets (`AF_UNIX`)

- Respect Linux's 108-byte `sun_path` ceiling (including NUL terminator). Use descriptor-relative
  addressing or short workspace-relative paths when temporary directories exceed the limit.
- Require `0700` parent directories, verify same-UID callers via `SO_PEERCRED`, enforce fail-closed
  deadlines, and unlink socket files deterministically on exit or error.

## Linkage & Verification

- Preserve `libc.so.6` + `libm.so.6`-only dynamic linkage (`readelf -d ./pdxh | grep NEEDED`); never
  link `libseccomp`, `libsqlite3`, `libcurl`, or `openssl`.
- Always run `BLOOD_CPU=generic blood build -o ./pdxh` before `blood test --engine native` so
  sandbox and VFS tests execute the newly compiled `__sandbox_init` / `__git_sandbox` entrypoints.
