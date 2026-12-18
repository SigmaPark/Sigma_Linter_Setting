#!/bin/sh
set -eu

export MSYS=winsymlinks:nativestrict

repo=$(cd "$(dirname "$0")" && pwd -P)
stamp=$(date +%Y%m%d-%H%M%S)
fails=0
warns=0

usage() {
	cat <<EOF
usage: sh setup.sh [install]             put slint on PATH
       sh setup.sh claude                register the skill and the review agent with Claude Code
       sh setup.sh project <dir>         turn on the agent hook in the C++ project at <dir>
       sh setup.sh unproject <dir>       turn the agent hook off again
       sh setup.sh doctor [<dir>]        check only, change nothing (and the hook in <dir>)
EOF
}

ok() { printf '  ok      %s\n' "$*"; }
warn() { printf '  warn    %s\n' "$*"; warns=$((warns + 1)); }
fail() { printf '  FAIL    %s\n' "$*"; fails=$((fails + 1)); }

python_bin() {
	for p in python3 python; do
		if command -v "$p" >/dev/null 2>&1; then
			command -v "$p"
			return
		fi
	done
	return 1
}

same_content() {
	if [ -d "$1" ]; then
		diff -rq "$1" "$2" >/dev/null 2>&1
	else
		cmp -s "$1" "$2"
	fi
}

link_state() {
	src=$1
	dst=$2
	if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
		echo linked
	elif [ -e "$dst" ] && ! [ -L "$dst" ] && same_content "$src" "$dst"; then
		echo copy
	elif [ -e "$dst" ] || [ -L "$dst" ]; then
		echo other
	else
		echo missing
	fi
}

link_one() {
	src=$1
	dst=$2
	case "$(link_state "$src" "$dst")" in
		linked) ok "$dst"; return ;;
		copy) ok "$dst (copy, up to date)"; return ;;
		other)
			mv "$dst" "$dst.bak.$stamp"
			printf '  backup  %s\n' "$dst.bak.$stamp"
			;;
	esac
	mkdir -p "$(dirname "$dst")"
	if ln -s "$src" "$dst" 2>/dev/null && [ -L "$dst" ]; then
		printf '  linked  %s -> %s\n' "$dst" "$src"
	else
		rm -rf "$dst"
		cp -R "$src" "$dst"
		printf '  copied  %s (symlinks unavailable; run setup.sh again after git pull)\n' "$dst"
	fi
}

check_link() {
	case "$(link_state "$1" "$2")" in
		linked) ok "$2" ;;
		copy) ok "$2 (copy)" ;;
		other) fail "$2 is not this repository's file (run: sh setup.sh)" ;;
		missing) fail "$2 is missing (run: sh setup.sh)" ;;
	esac
}

bin_dir() {
	printf '%s\n' "$HOME/.local/bin"
}

hook_command() {
	printf '"%s/bin/slint" --hook\n' "$repo"
}

do_install() {
	[ $# -eq 0 ] || { usage >&2; exit 2; }
	echo "[bin] $(bin_dir)"
	link_one "$repo/bin/slint" "$(bin_dir)/slint"
	case ":$PATH:" in
		*":$(bin_dir):"*) ;;
		*) warn "$(bin_dir) is not on PATH; add it to call slint by name" ;;
	esac
	echo "[tools]"
	"$repo/bin/slint" --which | sed 's/^/  /' || fail "slint cannot run here (see the message above)"
	echo
	echo "Next: sh setup.sh claude, then sh setup.sh project <dir> in each C++ project"
}

claude_home() {
	printf '%s\n' "$HOME/.claude"
}

skill_src() {
	printf '%s\n' "$repo/claude/skills/sigma-lint"
}

agent_src() {
	printf '%s\n' "$repo/claude/agents/sigma-lint-reviewer.md"
}

do_claude() {
	[ $# -eq 0 ] || { usage >&2; exit 2; }
	home=$(claude_home)
	echo "[claude] $home"
	link_one "$(skill_src)" "$home/skills/sigma-lint"
	link_one "$(agent_src)" "$home/agents/sigma-lint-reviewer.md"
}

check_claude() {
	home=$(claude_home)
	echo "[claude]"
	for pair in "$(skill_src)|$home/skills/sigma-lint" "$(agent_src)|$home/agents/sigma-lint-reviewer.md"; do
		src=${pair%%|*}
		dst=${pair#*|}
		case "$(link_state "$src" "$dst")" in
			linked|copy) ok "$dst" ;;
			*) warn "$dst not registered (run: sh setup.sh claude)" ;;
		esac
	done
}

project_dir() {
	[ $# -eq 1 ] || { usage >&2; exit 2; }
	[ -d "$1" ] || { echo "setup.sh: no such directory: $1" >&2; exit 2; }
	(cd "$1" && pwd -P)
}

settings_of() {
	printf '%s\n' "$1/.claude/settings.local.json"
}

edit_hook() {
	py=$(python_bin) || { echo "setup.sh: python is needed to edit $2" >&2; exit 1; }
	mkdir -p "$(dirname "$2")"
	"$py" - "$1" "$2" "$(hook_command)" <<'EOF'
import json, os, sys
action, path, command = sys.argv[1:4]
data = {}
if os.path.exists(path):
    with open(path) as f:
        text = f.read().strip()
    if text:
        data = json.loads(text)
hooks = data.setdefault("hooks", {})
groups = hooks.get("PostToolUse", [])
mine = lambda h: h.get("type") == "command" and h.get("command", "").endswith('slint" --hook')
kept = []
for g in groups:
    g["hooks"] = [h for h in g.get("hooks", []) if not mine(h)]
    if g["hooks"]:
        kept.append(g)
if action == "add":
    kept.append({
        "matcher": "Edit|Write|MultiEdit",
        "hooks": [{"type": "command", "command": command, "timeout": 180}],
    })
if kept:
    hooks["PostToolUse"] = kept
else:
    hooks.pop("PostToolUse", None)
if not hooks:
    data.pop("hooks", None)
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
EOF
}

hook_state() {
	f=$(settings_of "$1")
	[ -f "$f" ] || { echo missing; return; }
	if grep -qF "$(hook_command | sed 's/"/\\"/g')" "$f"; then
		echo current
	elif grep -q 'slint\\" --hook' "$f"; then
		echo stale
	else
		echo missing
	fi
}

has_db() {
	[ -n "$(find "$1" -maxdepth 4 -name compile_commands.json -not -path '*/.git/*' 2>/dev/null | head -n 1)" ]
}

check_project() {
	dir=$1
	case "$(hook_state "$dir")" in
		current) ok "hook in $(settings_of "$dir")" ;;
		stale) fail "hook in $(settings_of "$dir") points at another slint (run: sh setup.sh project $dir)" ;;
		missing) fail "no hook in $(settings_of "$dir") (run: sh setup.sh project $dir)" ;;
	esac
	if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
		if git -C "$dir" check-ignore -q "$(settings_of "$dir")"; then
			ok ".claude/settings.local.json is ignored by git"
		else
			warn ".claude/settings.local.json is not ignored by git; it holds a path of this device, add it to .gitignore"
		fi
	fi
	if has_db "$dir"; then
		ok "compile_commands.json found"
	else
		warn "no compile_commands.json yet; configure with -DCMAKE_EXPORT_COMPILE_COMMANDS=ON, until then edits are not checked"
	fi
}

do_project() {
	dir=$(project_dir "$@")
	echo "[project] $dir"
	edit_hook add "$(settings_of "$dir")"
	printf '  hooked  %s\n' "$(settings_of "$dir")"
	check_project "$dir"
	echo
	echo "Restart Claude Code in that project, or open /hooks, for the hook to take effect."
}

do_unproject() {
	dir=$(project_dir "$@")
	echo "[project] $dir"
	if [ -f "$(settings_of "$dir")" ]; then
		edit_hook remove "$(settings_of "$dir")"
	fi
	printf '  removed %s\n' "the slint hook from $(settings_of "$dir")"
}

do_doctor() {
	[ $# -le 1 ] || { usage >&2; exit 2; }
	echo "[bin]"
	check_link "$repo/bin/slint" "$(bin_dir)/slint"
	if command -v slint >/dev/null 2>&1; then
		ok "slint on PATH"
	else
		warn "slint not on PATH"
	fi
	echo "[tools]"
	if out=$("$repo/bin/slint" --which 2>&1); then
		printf '%s\n' "$out" | sed 's/^/  /'
		printf '%s\n' "$out" | grep -q 'not found' && warn "some modes are unavailable (see above)"
	else
		fail "$out"
	fi
	check_claude
	if [ $# -eq 1 ]; then
		dir=$(project_dir "$1")
		echo "[project] $dir"
		check_project "$dir"
	fi
	echo
	echo "$fails failure(s), $warns warning(s)"
	[ "$fails" -eq 0 ]
}

cmd=${1:-install}
[ $# -eq 0 ] || shift
case "$cmd" in
	install) do_install "$@" ;;
	claude) do_claude "$@" ;;
	project) do_project "$@" ;;
	unproject) do_unproject "$@" ;;
	doctor) do_doctor "$@" ;;
	-h|--help|help) usage ;;
	*) usage >&2; exit 2 ;;
esac
