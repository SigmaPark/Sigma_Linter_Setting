# Sigma Linter Setting

One clang-tidy configuration for every C++ project, and the tools to hold code to it: a runner
for people, a hook for AI agents, and a skill and review agent for Claude Code.

## Setup

```sh
git clone <remote> Sigma_Linter_Setting
cd Sigma_Linter_Setting
sh setup.sh                    # put slint on PATH (~/.local/bin)
sh setup.sh claude             # register the sigma-lint skill and the sigma-lint-reviewer agent
sh setup.sh project <dir>      # turn on the agent hook in a C++ project
sh setup.sh doctor <dir>       # check; exit code 0 means everything is in place
```

Requirements: clang-tidy (any name `clang-tidy` or `clang-tidy-NN`), Python for the hook and the
diff modes, and a `compile_commands.json` in the project (CMake:
`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON`).

## Two tiers

`.clang-tidy` is the only configuration. Every check in it belongs to one of two tiers:

| Tier | In `.clang-tidy` | Effect |
|---|---|---|
| Rule | `Checks` and `WarningsAsErrors` | slint exits 1; the hook blocks the agent until it is fixed |
| Indicator | `Checks` only | reported, never blocks |

A rule is something that can be satisfied as often as the code allows without making the code
worse, so the cheapest way to satisfy it is also the right one. Anything that needs judgement is
an indicator: it informs a person, and it is not a target for an agent.

slint passes this file with `--config-file`; a `.clang-tidy` inside a project is never read.

## slint

```sh
slint <file|dir>...        # whole files
slint --diff [<rev>]       # lines changed since <rev> (default HEAD)
slint --diff <a>..<b>      # lines changed between two revisions
slint --commit <rev>       # lines changed by one commit
slint --staged             # lines staged for the next commit
slint --which              # tools and configuration in use
```

Exit status: 0 no rule violated, 1 a rule violated, 2 something could not be checked.

## The agent hook

`setup.sh project <dir>` adds a PostToolUse hook to `<dir>/.claude/settings.local.json`. After an
agent edits a C/C++/CUDA file:

- only the lines changed since HEAD are judged (a new file is judged whole);
- rule violations go back to the agent, which must fix them;
- indicator warnings are passed along as one line and do not block;
- adding `NOLINT` is blocked.

`setup.sh unproject <dir>` removes the hook again.

## Reviews on request

Ask Claude Code to have `sigma-lint-reviewer` review a scope, for example "review the last commit
with sigma-lint-reviewer, fix mode". It runs slint, fixes rule violations or only reports them,
and returns a fixed-format report. It never commits.
