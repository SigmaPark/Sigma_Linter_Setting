# Sigma Linter Setting

One clang-tidy configuration for every C++ and CUDA project, and the tools to hold code to it: a
runner for people, a hook for AI agents, and a skill and review agent for Claude Code.

## Setup

```sh
git clone <remote> Sigma_Linter_Setting
cd Sigma_Linter_Setting
sh setup.sh                    # put slint on PATH (~/.local/bin)
sh setup.sh claude             # register the sigma-lint skill and the sigma-lint-reviewer agent
sh setup.sh project <dir>      # turn on the agent hook in a C++ project
sh setup.sh doctor <dir>       # check; exit code 0 means everything is in place
```

Requirements: clang-tidy 21 or later (any name `clang-tidy` or `clang-tidy-NN`), Python, and a
`compile_commands.json` in the project (CMake: `-DCMAKE_EXPORT_COMPILE_COMMANDS=ON`). CUDA files
also need a CUDA toolkit on the device; a database written for nvcc is translated for clang.

## The rules

`.clang-tidy` is the only configuration; slint passes it with `--config-file`, so a `.clang-tidy`
inside a project is never read. Every check in it is a rule:

1. No access to a variable after `std::move`.
2. No dangling reference to an object whose lifetime has ended.
3. No size computed by `sizeof` on a pointer.
4. `override` is mandatory.
5. No read of an uninitialized value (a variable written on every path before its first read is
   initialized).
6. Private and protected functions, variables, type aliases and type names start with `_`.
7. Class, struct, union and enum names start with an upper-case letter after any leading `_`.
8. Macros use only capitals, digits and `_`.
9. In a source file (`.cpp`, `.cc`, `.cxx`, `.cu`), whatever no header declares is defined in
   `namespace { namespace inner { ... } }` and used as `inner::Name`. Namespace-scope `static` is
   left only to operators and ADL-found functions (`swap`, `begin`, `end`, ...) on a type declared
   elsewhere, which must sit in that type's namespace.

A rule is something that can be satisfied as often as the code allows without making it worse, so
the cheapest way to satisfy it is also the right one. Checks that need judgement would be
indicators (in `Checks`, not in `WarningsAsErrors`): reported, never enforced. There are none yet.

## slint

```sh
slint <file|dir>...        # whole files
slint --diff [<rev>]       # lines changed since <rev> (default HEAD)
slint --diff <a>..<b>      # lines changed between two revisions
slint --commit <rev>       # lines changed by one commit
slint --branch [<name>]    # lines changed by a branch's own commits (an SWGC branch as a whole)
slint --staged             # lines staged for the next commit
slint --which              # tools and configuration in use
```

Exit status: 0 no rule violated, 1 a rule violated, 2 something could not be checked.

## The agent hook

`setup.sh project <dir>` adds a PostToolUse hook to `<dir>/.claude/settings.local.json`. After an
agent edits a C/C++/CUDA file:

- only the lines changed since HEAD are judged (a new file is judged whole);
- rule violations go back to the agent, which must fix them;
- a violation that fails three checks in a row is given up and reported as 수정 실패;
- a file that cannot be checked is reported as 검사 불가;
- adding `NOLINT` is blocked unless the user approved it.

`setup.sh unproject <dir>` removes the hook again.

## Reviews on request

Ask Claude Code to have `sigma-lint-reviewer` review a scope, for example "review swgc/foo with
sigma-lint-reviewer, fix mode". It runs slint, fixes rule violations or only reports them, and
returns a report that puts every place in 수정 완료, 수정 실패, 검사 불가 or 승인 대기. It never
commits.
