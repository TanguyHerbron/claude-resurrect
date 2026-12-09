#!/bin/sh
# claude-resurrect: let tmux-resurrect restore Claude Code sessions.
# Load it after your tmux-resurrect options and before tmux-continuum.
# ponytail: tmux-resurrect types the path of resume.sh in the shell as it is,
# thus a plugin path with a space is not supported.
scripts="$(cd "$(dirname "$0")" && pwd)/scripts"

# tmux-resurrect restores a pane process only if this list has it.
processes=$(tmux show -gqv @resurrect-processes)
case " $processes " in
*" $scripts/resume.sh "* | " false " | " :all: ") ;;
*) tmux set -g @resurrect-processes "${processes:+$processes }$scripts/resume.sh" ;;
esac

# tmux-resurrect has only one hook option. Keep the hook of the user and run
# it first. tmux-resurrect adds the save file at the end of the hook.
hook=$(tmux show -gqv @resurrect-hook-post-save-layout)
case $hook in
*"$scripts/save.sh"*) ;;
'') tmux set -g @resurrect-hook-post-save-layout "$scripts/save.sh" ;;
*) tmux set -g @resurrect-hook-post-save-layout "claude_resurrect() { $hook \"\$1\"; $scripts/save.sh \"\$1\"; }; claude_resurrect" ;;
esac
