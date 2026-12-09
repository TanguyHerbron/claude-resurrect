#!/bin/sh
# Test claude-resurrect. The plugin entry runs on a separate tmux server.
# The scripts run with stubs for tmux, ps and claude.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
resume=$root/scripts/resume.sh
tmp=$(mktemp -d)
export CLAUDE_CONFIG_DIR="$tmp/claude"
mkdir -p "$tmp/bin" "$tmp/proc" "$CLAUDE_CONFIG_DIR/sessions" "$CLAUDE_CONFIG_DIR/projects/p"
fail() { echo "FAIL: $*"; exit 1; }
T() { tmux -S "$tmp/tmux" "$@"; }

# Three processes named claude give the save a real /proc/<pid>/cmdline.
printf '#!/bin/sh\nsleep 30\n' >"$tmp/proc/claude"
chmod +x "$tmp/proc/claude"
"$tmp/proc/claude" --effort max --resume S0 'Your last turn stopped' & p1=$!
"$tmp/proc/claude" --model 'opus[1m]' --dangerously-skip-permissions 'fix it; rm -rf x' & p2=$!
"$tmp/proc/claude" --verbose --effort max hello & p3=$!
trap 'kill $p1 $p2 $p3 2>/dev/null || :; T kill-server 2>/dev/null || :; rm -rf "$tmp"' EXIT
echo '{"kind":"interactive","sessionId":"S1"}' >"$CLAUDE_CONFIG_DIR/sessions/$p1.json"
echo '{"kind":"interactive","sessionId":"S2"}' >"$CLAUDE_CONFIG_DIR/sessions/$p2.json"
echo '{"kind":"interactive","sessionId":"S3"}' >"$CLAUDE_CONFIG_DIR/sessions/$p3.json"

# Plugin entry: it adds resume.sh to the restore list, and keeps the hook of
# the user. A second load (a config reload) changes nothing.
T -f /dev/null new-session -d
T set -g @resurrect-processes ssh
T set -g @resurrect-hook-post-save-layout "echo user >$tmp/log"
T run-shell "$root/claude-resurrect.tmux"
T run-shell "$root/claude-resurrect.tmux"
[ "$(T show -gv @resurrect-processes)" = "ssh $resume" ] || fail "processes: $(T show -gv @resurrect-processes)"
hook=$(T show -gv @resurrect-hook-post-save-layout)
[ "$hook" = "claude_resurrect() { echo user >$tmp/log \"\$1\"; $root/scripts/save.sh \"\$1\"; }; claude_resurrect" ] || fail "hook: $hook"
T set -g @resurrect-processes false
T run-shell "$root/claude-resurrect.tmux"
[ "$(T show -gv @resurrect-processes)" = false ] || fail "processes false: $(T show -gv @resurrect-processes)"

# Panes s:1.0 to s:1.2 (shell pids 100 to 300) run claude, s:1.3 a shell.
# The claude processes of parents 1400 and 4000 must not go to pane s:1.3 (400).
printf '#!/bin/sh\nprintf "s\\t1\\t0\\t100\\ns\\t1\\t1\\t200\\ns\\t1\\t2\\t300\\ns\\t1\\t3\\t400\\n"\n' >"$tmp/bin/tmux"
printf '#!/bin/sh\necho "  100 %s\n  200 %s\n  300 %s\n 1400 %s\n 4000 %s"\n' $p1 $p2 $p3 $p3 $p3 >"$tmp/bin/ps"
printf '#!/bin/sh\necho "$@"\n' >"$tmp/bin/claude"
chmod +x "$tmp/bin/"*

pane() { printf 'pane\ts\t1\t1\t:*\t%s\tt\t:/x\t0\t%s\t:%s\n' "$@"; }
{ pane 0 claude 'claude --effort max --resume S0 Your last turn stopped'
  pane 1 claude 'claude --model opus[1m] --dangerously-skip-permissions fix it; rm -rf x'
  pane 2 claude 'claude --verbose --effort max hello'
  pane 3 zsh ''; } >"$tmp/save"
{ pane 0 claude "$resume S1 --effort max"
  pane 1 claude "$resume S2 --model 'opus[1m]'"
  pane 2 claude "$resume S3 --verbose --effort max"
  pane 3 zsh ''; } >"$tmp/want"

# save: tmux-resurrect runs the hook as eval "HOOK FILE".
PATH="$tmp/bin:$PATH" bash -c 'eval "$1 $(printf "%q " "$2")"' _ "$hook" "$tmp/save"
[ "$(cat "$tmp/log")" = "user $tmp/save" ] || fail "hook of the user: $(cat "$tmp/log")"
cmp -s "$tmp/save" "$tmp/want" || fail "save:
$(cat "$tmp/save")"

# resume: no transcript (no message yet) starts a new session.
[ "$(PATH="$tmp/bin:$PATH" "$resume" S1 --effort max)" = "--effort max" ] || fail "no transcript"

# resume: $2 is the expected result for transcript $1.
check() {
	printf '%s\n' "$1" >"$CLAUDE_CONFIG_DIR/projects/p/S1.jsonl"
	case $(PATH="$tmp/bin:$PATH" "$resume" S1 --effort max) in
	"--effort max --resume S1 Your last turn"*) got='continue' ;;
	"--effort max --resume S1") got='wait' ;;
	*) got='error' ;;
	esac
	[ "$got" = "$2" ] || fail "want $2, got $got: $1"
}
done='{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Done."}]}}'
check "$done" wait
check '{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use"}]}}' continue
check '{"type":"user","message":{"content":[{"type":"tool_result","content":"Exit code 137"}]}}' continue
check '{"type":"user","message":{"content":"Fix the bug"}}' continue
check '{"type":"user","message":{"content":"<task-notification>x</task-notification>"}}' continue
check '{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}' wait
check '{"type":"user","message":{"content":"<command-name>/clear</command-name>"}}' wait
check "$done
{\"type\":\"user\",\"isCompactSummary\":true,\"message\":{\"content\":\"This session is being continued\"}}
{\"type\":\"system\",\"subtype\":\"turn_duration\"}
{\"type\":\"user\",\"mess" wait
echo PASS
