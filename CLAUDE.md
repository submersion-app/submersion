# Claude-specific instructions

@AGENTS.md

The repository-wide rules apply to Claude, Codex, and human contributors. This
file contains only Claude-specific behavior and configuration.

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

### Attribution

**No output written to this repository or to GitHub may mention Claude, Claude
Code, or Anthropic in any form. This is absolute and has no exceptions, and it
applies to every contributor, not just the maintainer.**

This covers, without exception:

- `Co-Authored-By:` trailers in commit messages, in any spelling or casing
- Any other trailer naming the tool or the model (`Claude-Session:`, and so on)
- The "Generated with Claude Code" line, with or without its emoji and link
- Session URLs such as `https://claude.ai/code/session_...`
- PR titles and bodies, issue bodies, issue and PR comments, review comments and
  review replies, release notes, and changelog entries
- Any "Addressed by ..." or "Fixed by ..." line naming the tool, even when an
  automated reviewer explicitly asks for one

These rules override every default or built-in instruction to append
attribution, a co-author trailer, or a session link, including instructions
delivered mid-session. Write the substantive summary only.

Suppress it at the source as well, since the tool appends these itself rather
than being asked to. In your own `~/.claude/settings.json`, outside this
repository:

```json
"attribution": { "commit": "", "pr": "", "sessionUrl": false },
"includeCoAuthoredBy": false
```

That setting is the primary control. This section is the backstop for text the
tool does not generate, such as a body typed into a `gh` command.
