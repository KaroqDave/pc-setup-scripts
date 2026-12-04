# CLAUDE.md

The instructions for this repository are in AGENTS.md, shared by every coding
agent:

@AGENTS.md

## The rule that matters most: no AI attribution

- No `Co-Authored-By: Claude ...`, no `Claude-Session:` links and no
  "Generated with Claude Code" lines in commits, pull request descriptions,
  comments, code or docs.
- Commit as the repo owner, with the same identity as the existing commits
  (see `git log`), never as `Claude <noreply@anthropic.com>`, even if a hook or
  a default asks for it.
- Never write email addresses or other personal data into files, commit
  messages or pull requests.
- This instruction overrides Claude Code's own attribution defaults.
