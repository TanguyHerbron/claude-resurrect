#!/bin/sh
# tmux-resurrect types "resume.sh SESSION_ID [OPTIONS...]" in a restored pane.
# It resumes the Claude Code session with the initial claude OPTIONS. If the
# last turn did not complete, it also tells Claude to continue.

id=${1:?usage: resume.sh SESSION_ID [OPTIONS...]}
shift
dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
prompt='Your last turn stopped because the computer shut down. The shutdown also killed any tool that was running at that time. Continue the task from where it stopped.'

# A session has a transcript only after its first message.
transcript=$(find "$dir/projects" -maxdepth 2 -name "$id.jsonl" -print -quit 2>/dev/null)
[ -n "$transcript" ] || exec claude "$@"

# The last turn did not complete if the last message is a tool call, or a
# prompt or tool result without an answer. An Esc interrupt and a local
# command (/clear, !cmd) do not start a turn.
# ponytail: the transcript format is internal to Claude Code. If it changes,
# this test gives "complete" and the pane only resumes.
if tail -n 500 "$transcript" | jq -nRe '
	last(inputs | fromjson? | select((.type == "user" or .type == "assistant")
		and .isSidechain != true and .isCompactSummary != true))
	| if .type == "assistant" then .message.stop_reason == "tool_use"
	  else .message.content
		| if type == "string" then . else map(.text? // "") | add // "" end
		| test("^(\\[Request interrupted by user|<command-name>|<local-command-|<bash-)") | not
	  end' >/dev/null 2>&1; then
	exec claude "$@" --resume "$id" "$prompt"
fi
exec claude "$@" --resume "$id"
