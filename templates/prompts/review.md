# Review code changes for bugs, security issues, and regressions

Review the following scope carefully using `git_inspect`, `code_search`, and `fs_read`: $ARGUMENTS

Focus on:
1. Correctness bugs, edge cases, and error handling gaps.
2. Security boundaries, input validation, path handling, and secret hygiene.
3. Missing or weak test coverage for the changed behavior.

Report concrete findings with file paths, line ranges, severity, and minimal root-cause fixes. If no issues are found, state what was verified and any residual risks.
