# Audit target module for safety invariants, trust boundaries, and failure modes

Audit the requested target using `fs_read`, `code_search`, and `git_inspect`: $ARGUMENTS

Check:
1. Trust boundaries, symlink/path traversal guards, and fail-closed error paths.
2. Resource bounds, timeouts, and deterministic cleanup on errors.
3. Secret scrubbing, ANSI sanitization, and persistence atomicity.

Present findings ordered by severity with exact evidence and concrete remediation steps.
