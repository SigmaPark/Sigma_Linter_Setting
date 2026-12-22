---
name: sigma-lint
description: >-
  Check C/C++/CUDA code against the user's clang-tidy rules with wuri, the runner of the
  Sigma_Linter_Setting repository: whole files or folders, one commit, a commit range, an SWGC
  branch, or the staged changes. Explains the rules, how to fix or report what wuri finds, the
  report categories the user expects (검사 불가, 수정 실패), and what must never be done to make
  it pass. Use when asked to lint or review code with clang-tidy, when the wuri hook blocks an
  edit, after finishing work on an SWGC branch, or when turning the hook on in a project.
---

# Sigma Linter Setting

Find the repository root first: this skill is a symlink to `<repo>/claude/skills/sigma-lint`, so
resolve the real path of this file (`readlink -f`, or `pwd -P` inside its folder) and go up three
levels. `wuri` is `<repo>/bin/wuri`, usually also on PATH.

## Layout

| Path | Role |
|---|---|
| `.clang-tidy` | The one configuration. wuri always passes it with `--config-file`, so a `.clang-tidy` inside the checked project is ignored. |
| `bin/wuri` | The runner: files, diffs, branches, and the Claude Code hook. |
| `bin/wuri-overload` | The overloading test of the last rule, run by wuri after clang-tidy on every file. It uses clang-query, because a clang-tidy custom check cannot compare names. |
| `setup.sh` | Puts wuri on PATH, turns the hook on or off per project, checks the installation. |
| `claude/skills/sigma-lint/` | This skill. |
| `claude/agents/sigma-lint-reviewer.md` | The subagent that reviews a given scope with this skill. |

## The rules

Every check in `.clang-tidy` is a rule: a violation makes wuri exit 1 and makes the hook block.

| Rule | Checks |
|---|---|
| No access to a variable after `std::move` | `bugprone-use-after-move` |
| No dangling reference to an object whose lifetime has ended | `bugprone-dangling-handle`, `bugprone-return-const-ref-from-parameter`, `clang-analyzer-core.StackAddressEscape`, `clang-analyzer-cplusplus.InnerPointer`, `clang-analyzer-cplusplus.NewDelete`, `clang-diagnostic-dangling*`, `clang-diagnostic-return-stack-address` |
| No size computed by `sizeof` on a pointer | `bugprone-sizeof-expression`, `clang-diagnostic-sizeof-pointer-memaccess`, `-sizeof-array-argument`, `-sizeof-pointer-div` |
| `override` is mandatory (and no `virtual` beside it) | `modernize-use-override` |
| No read of an uninitialized value. A variable without an initializer is fine when every path writes it before the first read | `clang-diagnostic-uninitialized`, `-sometimes-uninitialized`, `clang-analyzer-core.uninitialized.*`, `clang-analyzer-core.UndefinedBinaryOperatorResult` |
| Private and protected functions, variables, type aliases and class/struct/union/enum names start with `_` | `readability-identifier-naming` (members, methods), `custom-nonpublic-prefix` (types, aliases, static data members) |
| The first letter of a class/struct/union/enum name is upper case, after any leading `_` (`Foo`, `_Impl`, `Pointer_rs`) | `readability-identifier-naming` |
| Macros use only capitals, digits and `_` | `readability-identifier-naming` |
| In a source file (`.cpp`, `.cc`, `.cxx`, `.cu`), whatever no header declares (function, variable, class/struct/union/enum, type alias) is defined in `namespace { namespace inner { ... } }`, and nothing else sits directly in the anonymous namespace | `misc-use-internal-linkage`, `custom-local-outside-inner`, `custom-stray-namespace-in-anonymous` |
| Namespace-scope `static` only for a function that overloads an operator or a function declared outside the file, and that takes no type from the anonymous namespace. A literal operator (`operator""_km`) is not taken for an operator: it passes only if its name is declared outside the file | `custom-static-at-namespace-scope` (static variables, and static functions taking a type from the anonymous namespace), `wuri-static-overload` (from `bin/wuri-overload`: a static function whose name is neither an operator nor declared outside the file) |

An override keeps its base name even when it is declared private.

`misc-use-internal-linkage` says "can be made static or moved into an anonymous namespace". Do
neither: move the entity into `namespace { namespace inner { ... } }` and call it as `inner::Name`.
A definition may stay where it is if its declaration moves into `inner` and the definition is
written as `inner::Name`. Keep `static` only for what the last rule allows: an overload of an
operator or of a function declared outside the file, on a type from elsewhere, placed in that
type's namespace (`namespace lib { static std::ostream& operator<<(std::ostream&, const Y&); }`).
Moving such a function into `inner` breaks it: range-for cannot find `begin`/`end`, and
`using std::swap; swap(a, b);` silently calls `std::swap`. `wuri-static-overload` is not a
clang-tidy check, but `NOLINT`, `NOLINTNEXTLINE` and `NOLINTBEGIN`/`NOLINTEND` silence it exactly
as they silence a clang-tidy check, and need the same approval.

Indicators, checks that only inform, would be in `Checks` but not in `WarningsAsErrors`. There
are none now. The list is the user's decision: do not edit `.clang-tidy`.

## Commands

```sh
wuri <file|dir>...           # whole files; folders are searched for C/C++/CUDA sources
wuri --diff [<rev>]          # lines changed since <rev> (default HEAD), working tree included
wuri --diff <a>..<b>         # lines changed between two revisions
wuri --commit <rev>          # lines changed by one commit
wuri --branch [<name>]       # lines changed by the commits of a branch (default: the current one)
wuri --staged                # lines staged for the next commit
wuri --which                 # which clang-tidy, Python and configuration are used
```

Options: `-p <build-dir>` names the folder holding `compile_commands.json` (otherwise wuri looks up
from the file to the git root, then takes the newest one up to four levels under the git root);
`-c <config>` exists for experiments only, never to pass a review.

Exit status: `0` no rule violated, `1` a rule violated, `2` something could not be checked. Exit 2
is not a pass.

All diff modes analyse the working tree. For a range or an older commit, its end must be checked
out, or line numbers will not match; `--branch` refuses a branch that is not checked out.

Requirements: clang-tidy 21 or later (the custom check needs it; an older one makes wuri stop),
Python, and a `compile_commands.json`. CUDA files work with a database written for clang or for
nvcc (wuri translates nvcc commands), but clang needs a CUDA toolkit on the device; without one,
CUDA files cannot be checked.

## SWGC branches

Work on an `swgc/<name>` branch is judged as a whole: from the commit the branch grew from to its
last commit. When the SWGC work is done, with the branch checked out:

```sh
wuri --branch
```

Fix what it reports with further SWGC commits (one fix, one commit, its reason in the message),
then run it again.

## The hook

`sh setup.sh project <dir>` adds a PostToolUse hook to `<dir>/.claude/settings.local.json`. After
every Edit, Write or MultiEdit of a C/C++/CUDA file it runs `wuri --hook`:

- A tracked file is checked only on lines that differ from HEAD; an untracked file is checked
  whole.
- Rule violations block: the diagnostics come back, fix them before going on.
- After the same violation has failed three checks in a row, the hook stops blocking on it and
  says so: stop editing for it and report it as 수정 실패.
- When the file cannot be checked, the hook says 검사 불가 and why: report it so.
- A file that does not compile yet is not judged; if it still does not compile at the end, report
  검사 불가.
- Adding `NOLINT` blocks (see below).

## Fixing a rule violation

1. Read the diagnostic and the code around it. clang-tidy's suggested fix (`override` under the
   caret, a renamed identifier) is usually right; apply it by editing the source, keeping the
   project's code style (the Sigma code style by default). A rename must be applied to every use.
2. Change only what the diagnostic is about. Behaviour must stay the same.
3. Check again (the hook does this on its own; otherwise run wuri on the same scope). A fix can
   expose the next diagnostic.
4. If the same violation fails three checks in a row, stop. It is 수정 실패: report it with what
   was tried, instead of forcing a change that alters behaviour or design.

## NOLINT

`NOLINT`, `NOLINTNEXTLINE` and `NOLINTBEGIN` are forbidden unless the user approves that very
suppression beforehand. When one seems unavoidable (code that must read a moved-from object on
purpose, for example), do not write it: stop, report the place, the check and why it cannot be
fixed, and wait. Only after the user approves may it be written, and the report lists it.

## Never

- Never edit `.clang-tidy`, pass another configuration, or add a `.clang-tidy` to the project to get
  a pass.
- Never add comments to the code to explain a warning away. Explanations go in the report.
- Never touch code outside the requested scope to make the numbers look better.
- Never commit unless the task is SWGC work that asks for commits.

## Report

Every place ends in one of four states: 수정 완료 (fixed), 수정 실패 (three failed checks), 검사
불가 (could not be checked), or 승인 대기 (waiting for the user's NOLINT approval).

```
Scope:      <files | commit | range | branch | staged>, command used
Result:     <n> rule violation(s), exit <code>
수정 완료:  <file>:<line> [check] what changed
수정 실패:  <file>:<line> [check] what was tried, why it did not pass
검사 불가:  <file> why it could not be checked
승인 대기:  <file>:<line> [check] why a NOLINT seems unavoidable
NOLINT:     every NOLINT written in scope, with the approval it rests on
```
