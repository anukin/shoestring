# Shoestring

Shoestring runs coding tasks on your Mac using Claude Code, Codex or opencode.
With `shoestring do`, Claude uses a planning call to draft the work. You
approve the plan, a worker makes its changes in a private Git worktree, and
Shoestring runs your checks on the resulting commit. You inspect the diff
and decide whether to merge it.

For example, a recorded run fixed a Python calculator and printed:

```text
Task fix-add: accepted at f47ae6ee6f2b.
All checks passed at f47ae6ee6f2b.
```

The final check ran two tests. The original checkout still held the
unimplemented function until the operator fetched and merged the commit.
[See the recorded run](plans/evidence/07a-cli-work-loop/README.md#attempt-2-plan-edit-approve-sandboxed-elf-result-passed)
or [try the same task](docs/getting-started.md#6-run-your-first-task).

![The Sessions page: a coordinator session with a held dispatch waiting for you](docs/images/session.png)

> **Status:** pre-release (0.2.0). Built and tested on **macOS on Apple
> silicon**; no other platform is supported yet. No packaged release has been
> published, so today you install from source. See
> [supported platforms and feature status](docs/support.md) and
> [known limitations](docs/limitations.md).

## Why use it

- **Inspect changes before merging.** Workers make repository changes in a
  private worktree. Shoestring prints the commit and the Git commands to
  bring it into your checkout.
- **Choose worker permissions.** Claude worker commands can reach hosts you
  allow. Codex command networking is off by default and can be enabled for
  all hosts. opencode's fixed sandbox allows network access by default.
  Claude and Codex workers can ask for permission to run a command outside
  their sandbox. [Worker permissions](docs/coordinator.md#teams-and-agents-iteration-16)
- **Run your own checks.** Shoestring runs the required checks on the commit
  it offers you. Optional cross-review sends the diff to a model from another
  vendor before acceptance.
- **Decide when to use a subscription.** Shoestring checks available usage
  readings and defers work when a reserve is breached. Claude's readings
  can defer a task but cannot authorize it alone. opencode reports no
  remaining allowance. You can confirm a task with unreadable usage or give
  a coordinator a limited number of pre-approvals. Grants also limit models,
  dispatch counts and time. Your provider determines charges.
- **Keep the work history.** Goals, plans, runs, checks and reviews are
  recorded in local SQLite. After a restart you can inspect the record,
  including interrupted runs.

## Two ways to work

| | `shoestring do` | `shoestring chat` |
| --- | --- | --- |
| You give it | one request in plain words | a conversation |
| Who plans | Claude drafts a plan for you to approve before workers start | a coordinator agent (Claude Code, Codex or opencode) that splits work into dispatches |
| What runs | that plan's tasks, one goal at a time | EXPLORE (read-only questions), IMPLEMENT and REVIEW dispatches, within a grant you set |
| Best for | a single, well-defined change | larger work, investigation, several tasks, mixing vendors |

**Start with `shoestring do`.** It has the fewest moving parts and shows the
whole loop — plan, approve, run, check, merge — on one change. Move to
`shoestring chat` when you want an agent to break work down for you.

## Get started

The [getting-started guide](docs/getting-started.md) walks one path from a
fresh Mac to a merged result:

1. Install the prerequisites and build Shoestring from source.
2. Initialize state and run `shoestring setup` to pick your agents.
3. Start the service and leave it running.
4. In a clean Git repository, run your first `shoestring do`.
5. Watch it, then inspect and merge the verified commit.

The short version, once the prerequisites are installed:

```sh
git clone https://github.com/anukin/shoestring.git
cd shoestring
mix setup
mix chat_client.check                   # builds the terminal chat screen
ln -s "$PWD/bin/shoestring" /opt/homebrew/bin/shoestring
shoestring setup                        # check agent CLIs, choose the default agent
mix phx.server                          # leave running; UI at http://localhost:4000
```

Then, open a second terminal in the Shoestring checkout. This creates a new
calculator repository with two failing tests and starts a real planning call
using your signed-in Claude Code CLI after any required usage confirmation:

```sh
demo=$(sh tools/examples/calculator.sh) && cd "$demo" &&
  shoestring do "make add() return the sum of its arguments" --test test/test_calc.py
```

## The web UI

The service serves a local UI at <http://localhost:4000>:

| Page | What it shows |
| --- | --- |
| **Usage** | each provider account's reported allowance, its reset times, and whether the reading is fresh |
| **Teams** | named teams that assign an agent to each role (Coordinator, Explorer, Implementer, Reviewer) |
| **Agents** | each agent's model, time limit, sandbox and extra permissions |
| **Sessions** | coordinator sessions, what each agent is doing, and anything waiting for you |
| **Lessons** | per-repository rules agents have proposed, and your decisions on them |
| **Settings** | shared defaults such as how many tasks may run at once |

| Usage | Teams |
| --- | --- |
| ![Usage](docs/images/usage.png) | ![Teams](docs/images/teams.png) |
| **Agents** | **Lessons** |
| ![Agents](docs/images/agents.png) | ![Lessons](docs/images/lessons.png) |

Work itself is started, approved and integrated from the CLI; the UI is for
configuration, oversight and answering questions. Screenshots show synthetic
data (see [`tools/screenshots`](tools/screenshots/README.md)).

## How it works

Shoestring is a **supervisor**, not an agent. It owns the durable record —
goals, plans, tasks, runs, checks, reviews — and treats each agent CLI as a
replaceable worker behind an adapter.

```text
you ── shoestring do / chat ──▶ Shoestring service (local, loopback only)
                                   │  plans, grants, admission against usage
                                   │  durable SQLite trajectory
                                   ▼
                     sandboxed workers in private worktrees
                     (Claude Code · Codex · opencode)
                                   │
                                   ▼
                     checks ─▶ optional cross-vendor review ─▶ verified commit
```

The vocabulary you will meet in the CLI and docs — Cobbler, Elf, grant,
dispatch, trajectory — is explained in [concepts](docs/concepts.md).

## Documentation

The [documentation index](docs/README.md) is organised by task: install,
first run, working with `do` or `chat`, configuring agents and teams,
upgrading, troubleshooting, and reference material.

## Contributing and security

- [CONTRIBUTING.md](CONTRIBUTING.md): development setup (Elixir, Erlang,
  Rust, Python, Node), the gate (`mix precommit`), hermetic-test rules and
  how to report bugs.
- [SECURITY.md](SECURITY.md): how to report a vulnerability privately, and
  the trust boundary Shoestring is designed for (one local user, loopback
  only).
- [CHANGELOG.md](CHANGELOG.md): what has changed.

## License

Shoestring is released under the [MIT License](LICENSE). Release packages
carry that license and the notices of every bundled third-party component
(`THIRD_PARTY_NOTICES.md`).
