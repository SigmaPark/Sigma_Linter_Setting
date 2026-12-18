---
name: sigma-lint
description: >-
  Check C/C++/CUDA code against the user's clang-tidy rules with slint, the runner of the
  Sigma_Linter_Setting repository: whole files or folders, one commit, a commit range, or the
  staged changes. Explains the two tiers (rules that must be fixed, indicators that are only
  reported), how to fix or report what slint finds, and what must never be done to make it pass.
  Use when asked to lint or review code with clang-tidy, when the slint hook blocks an edit, or
  when turning the hook on in a project.
---

# Sigma Linter Setting

Find the repository root first: this skill is a symlink to `<repo>/claude/skills/sigma-lint`, so
resolve the real path of this file (`readlink -f`, or `pwd -P` inside its folder) and go up three
levels. `slint` is `<repo>/bin/slint`, usually also on PATH.

## Layout

| Path | Role |
|---|---|
| `.clang-tidy` | The one configuration. slint always passes it with `--config-file`, so a `.clang-tidy` inside the checked project is ignored. |
| `bin/slint` | The runner: files, diffs, and the Claude Code hook. |
| `setup.sh` | Puts slint on PATH, turns the hook on or off per project, checks the installation. |
| `claude/skills/sigma-lint/` | This skill. |
| `claude/agents/sigma-lint-reviewer.md` | The subagent that reviews a given scope with this skill. |

## Two tiers

| Tier | Where in `.clang-tidy` | clang-tidy prints | slint |
|---|---|---|---|
| Rule | in `Checks` and in `WarningsAsErrors` | `error: ... [check,-warnings-as-errors]` | exit 1; the hook blocks the edit |
| Indicator | in `Checks` only | `warning: ... [check]` | reported, never fails |

A rule is a check that can be satisfied as often as the code allows without making the code worse,
so meeting it is never a trick. An indicator measures something that needs judgement; driving its
count down mechanically would game it. Fix rules. Report indicators, and change code for one only
when the user asks.

Which checks sit in which tier is the user's decision. Do not edit `.clang-tidy`.

## Commands

```sh
slint <file|dir>...           # whole files; folders are searched for C/C++/CUDA sources
slint --diff [<rev>]          # only lines changed since <rev> (default HEAD), working tree included
slint --diff <a>..<b>         # only lines changed between two revisions
slint --commit <rev>          # only lines changed by one commit
slint --staged                # only lines staged for the next commit
slint --which                 # which clang-tidy, clang-tidy-diff, Python and configuration are used
```

Options: `-p <build-dir>` names the folder holding `compile_commands.json` (otherwise slint looks up
from the file to the git root, then takes the newest one up to four levels under the git root);
`-c <config>` exists for experiments only, never to pass a review.

Exit status: `0` no rule violated, `1` a rule violated, `2` something could not be checked (no
compile database, a compile error that stops analysis, a missing tool). Exit 2 is not a pass: say
what was not checked.

The diff modes analyse the working tree. For a range or an older commit, its end must be checked
out, or line numbers will not match.

## The hook

`sh setup.sh project <dir>` adds a PostToolUse hook to `<dir>/.claude/settings.local.json`. After
every Edit, Write or MultiEdit of a C/C++/CUDA file it runs `slint --hook`:

- A tracked file is checked only on lines that differ from HEAD; an untracked file is checked
  whole.
- Rule violations block: the diagnostics come back to the agent, which fixes them before going on.
- Indicators come back as one line of context and do not block.
- A file that does not compile yet, or a project without `compile_commands.json`, is not judged;
  the agent is told so.
- Adding `NOLINT` blocks the edit, whatever check it names.

## Fixing a rule violation

1. Read the diagnostic and the code around it. clang-tidy's suggested fix (`override` under the
   caret, and so on) is usually right; apply it by editing the source, keeping the project's code
   style (the Sigma code style by default).
2. Change only what the diagnostic is about. Behaviour must stay the same.
3. Run slint again on the same scope. A fix can expose the next diagnostic.
4. Repeat until exit 0, or until what remains cannot be fixed without changing behaviour or design;
   report those instead of forcing them.

## Never

- Never add `NOLINT`, `NOLINTNEXTLINE` or `NOLINTBEGIN`. Silencing is not fixing.
- Never edit `.clang-tidy`, pass another configuration, or add a `.clang-tidy` to the project to get
  a pass.
- Never add comments to the code to explain a warning away. Explanations go in the report.
- Never touch code outside the requested scope to make the numbers look better.
- Never commit. Leave changes in the working tree for the user.

## Report

```
Scope:      <files | commit | range | staged>, command used
Result:     <n> rule violation(s), <m> indicator warning(s), exit <code>
Fixed:      <file>:<line> [check] what changed          (one line each)
Remaining:  <file>:<line> [check] why it was not fixed  (one line each)
Indicators: <check> x<count>, ...                       (with the worst places if useful)
Unchecked:  what was not checked and why                (only when exit was 2)
```
