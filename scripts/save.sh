#!/bin/sh
# The tmux-resurrect "post-save-layout" hook: save.sh FILE
# In the save FILE, it replaces the command of each pane that runs an
# interactive Claude Code with "resume.sh SESSION_ID OPTIONS".

file=${1:?usage: save.sh FILE}
dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
resume="$(cd "$(dirname "$0")" && pwd)/resume.sh"
tab=$(printf '\t')

# Print the options of claude process $1 (with their values) in a form that is
# safe to give to the shell again. Stop at the first other argument, because
# it can be the launch prompt, and at the options that a resume adds.
# ponytail: claude does not tell which options take a value. Thus a one-word
# launch prompt after an option without a value ("claude --verbose hello")
# stays, and an option before an argument with a space is lost.
safe_options() {
	tr '\000\n' '\n\r' <"/proc/$1/cmdline" 2>/dev/null | {
		while IFS= read -r a && [ "${a##*/}" != claude ]; do :; done
		out='' prev=''
		while IFS= read -r a; do
			case $a in
			-r | --resume | -c | --continue | --session-id | --fork-session | --) break ;;
			'' | *[[:space:]\']*) case $prev in -*) out=${out% *} ;; esac; break ;;
			-*) ;;
			*) case $prev in -*) ;; *) break ;; esac ;;
			esac
			prev=$a
			case $a in *[!A-Za-z0-9._:/=@+,-]*) a="'$a'" ;; esac
			out="$out $a"
		done
		printf %s "$out"
	}
}

# Claude Code keeps $dir/sessions/<pid>.json for each running process.
# The pane shell is the parent of the claude process, as in the save FILE.
# Find all claude processes with one ps command: a pgrep command for each pane
# is too slow (10 s for 170 panes).
claudes=" $(ps -C claude -o ppid=,pid= | awk '{ printf "%s:%s ", $1, $2 }')"
map=$(tmux list-panes -a -F "#{session_name}$tab#{window_index}$tab#{pane_index}$tab#{pane_pid}" |
	while IFS=$tab read -r s w p pid; do
		case $claudes in *" $pid:"*) ;; *) continue ;; esac
		cpid=${claudes#*" $pid:"}
		cpid=${cpid%% *}
		id=$(jq -r 'select(.kind == "interactive") | .sessionId' "$dir/sessions/$cpid.json" 2>/dev/null)
		[ -n "$id" ] && printf '%s\t%s\t%s\t%s%s\n' "$s" "$w" "$p" "$id" "$(safe_options "$cpid")"
	done)
[ -n "$map" ] || exit 0

# Write to a temporary file first: a failure must not destroy the save.
printf '%s\n' "$map" | awk -F '\t' -v OFS='\t' -v resume="$resume" '
	NR == FNR { cmd[$1 FS $2 FS $3] = $4; next }
	$1 == "pane" && ($2 FS $3 FS $6) in cmd { $11 = ":" resume " " cmd[$2 FS $3 FS $6] }
	{ print }' - "$file" >"$file.tmp" && mv "$file.tmp" "$file"
