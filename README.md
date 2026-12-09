# claude-resurrect

A tmux plugin that restores Claude Code sessions with [tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect).
After a reboot, each pane that ran an interactive `claude` resumes its session, with the same options.

- If the last turn was complete (Claude waited for you), the session only resumes.
- If the shutdown stopped the last turn, Claude gets a prompt to continue the task.

## How it works

- **`claude-resurrect.tmux`** (loaded by TPM or `run-shell`) adds `scripts/resume.sh` to `@resurrect-processes`
  and `scripts/save.sh` to `@resurrect-hook-post-save-layout`.
  It keeps your values: an existing hook runs first, then `save.sh`.
- **`scripts/save.sh`** runs after tmux-resurrect writes the layout.
  For each pane that runs `claude`, it reads the session ID from `~/.claude/sessions/<pid>.json`
  and the options from `/proc/<pid>/cmdline`.
  It writes `…/scripts/resume.sh SESSION_ID OPTIONS` as the command of the pane.
- **`scripts/resume.sh`** is the command that tmux-resurrect types in the restored pane.
  It reads the end of the session transcript, then runs `claude OPTIONS --resume SESSION_ID`.
  If the last turn did not complete, it adds the continue prompt.

The last turn did not complete when the last message is a tool call, or a prompt or tool result without an answer.
An Esc interrupt and a local command (`/clear`, `!cmd`) do not count as an open turn.

## Requirements

Linux, tmux-resurrect, `jq`, procps `ps`.
Tested with Claude Code 2.1.339 (native install), tmux 3.8 and tmux-resurrect 4.0.0.
No Claude Code hook is necessary.

## Install

Load the plugin after your tmux-resurrect options and before tmux-continuum,
so that the options are ready before the automatic restore.

With [TPM](https://github.com/tmux-plugins/tpm), add this line, then press prefix + I:

```tmux
set -g @plugin 'TanguyHerbron/claude-resurrect'
```

Without TPM, clone the repository, add the `run-shell` line to `~/.tmux.conf`, and run `tmux source-file ~/.tmux.conf`:

```sh
git clone https://github.com/TanguyHerbron/claude-resurrect ~/.tmux/plugins/claude-resurrect
```

```tmux
run-shell ~/.tmux/plugins/claude-resurrect/claude-resurrect.tmux
```

After the install, save once (prefix + Ctrl-s, or wait for tmux-continuum).
You do not have to restart the Claude sessions that run now.

## Limits

- The session ID comes from the last save. A `/clear` or a new `claude` after the last save is not in it.
  The state of the turn comes from the transcript, thus it is the state at shutdown.
- The script keeps the options of `claude`, but not the launch prompt.
  Claude Code does not tell which options take a value. Thus:
  - an option directly before a prompt with spaces is lost: `claude --verbose "fix it"` restores without `--verbose`;
  - a one-word prompt after such an option stays: `claude --verbose hello` sends `hello` again.
- A session that waits for an answer (a question or a permission prompt) has an open tool call.
  The script continues it, and Claude asks again.
- `~/.claude/sessions/<pid>.json` and the transcript format are internal to Claude Code, and a new version can change them.
  Then the pane does not restore Claude, or it resumes without the continue prompt.
- The save file holds the path of `scripts/resume.sh`, and tmux-resurrect types it as it is: the path must not contain a space.

## Test

```sh
tests/test.sh
```

It loads the plugin on a separate tmux server, and runs the scripts with stubs for `tmux`, `ps` and `claude`.
