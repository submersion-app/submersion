# Claude-specific instructions

Read the repository-wide rules in [`AGENTS.md`](AGENTS.md) before working in
this repository. They apply to Claude, Codex, and human contributors; this file
contains only Claude-specific behavior and configuration.

- Use agents proactively.
- Do not add Claude, Claude Code, or Anthropic attribution, session URLs, or
  co-author trailers to repository or GitHub output.
- If Claude Code is used, disable its automatic attribution in the user's
  Claude configuration:

  ```json
  {
    "attribution": { "commit": "", "pr": "", "sessionUrl": false },
    "includeCoAuthoredBy": false
  }
  ```

The attribution restriction applies to Claude-specific output. It does not
establish a broader project policy for other tools; any such policy belongs in
the repository contribution guidance after an explicit project decision.
