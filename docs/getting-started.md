# Getting started

This guide takes one path from a Mac with nothing installed to a verified
change merged into a disposable calculator repository. It builds Shoestring from source,
because no packaged release has been published yet (see
[installation](install.md)).

Budget about 30 minutes, most of it compiling.

## 1. Check that your machine is supported

Shoestring currently supports **macOS on Apple silicon (arm64)** only. Worker
and check sandboxing use macOS `sandbox-exec`; on other platforms the service
may start, but checks refuse to run. See [support](support.md).

## 2. Install the prerequisites

| Tool | Version | Why | How |
| --- | --- | --- | --- |
| Xcode Command Line Tools | current | Git and the C compiler SQLite's driver needs | `xcode-select --install` |
| Erlang/OTP | 28 | runtime | `brew install elixir` installs both |
| Elixir | 1.19 | runtime and build | (as above) |
| Rust | 1.88 or newer, with `rustfmt` and `clippy` | builds the terminal helper and the chat screen | [rustup](https://rustup.rs), then `rustup component add rustfmt clippy` |
| Python | 3 | launches each worker in its own process group | ships with the Command Line Tools |
| Claude Code | a [tested version](support.md#agent-clis) | plans `shoestring do` requests; default coordinator | install it and sign in (`claude`) |
| Codex, opencode | optional | more worker and reviewer choices | install and sign in if you want them |

Prefer Homebrew (or another install outside your home folder) for Elixir and
Python: Shoestring's check sandbox cannot run a `mix` or `python3` installed
under your home directory, as version managers such as `asdf` or `mise` do.

This walkthrough uses your CLI sign-in. Planning and worker calls use the
provider account you select.

## 3. Build Shoestring

```sh
git clone https://github.com/anukin/shoestring.git
cd shoestring
mix setup
mix chat_client.check
```

`mix setup` fetches dependencies and creates the development database under
`.shoestring/dev` in the checkout. `mix chat_client.check` builds and tests the
terminal chat screen used by `shoestring chat`.

Put the `shoestring` command on your `PATH`. Either link it:

```sh
ln -s "$PWD/bin/shoestring" /opt/homebrew/bin/shoestring
```

or add the checkout's `bin/` directory to `PATH` in your shell profile. The
wrapper runs the same commands as an installed release, with this checkout's
code and state.

## 4. Choose your agents

```sh
shoestring setup
```

`setup` detects installed CLIs, checks sign-in where the CLI supports it,
and lists models without sending a task prompt. It suggests a Coordinator,
Worker and optional Reviewer and asks before saving your choices. For this walkthrough, select a Claude Coordinator with an
explicit model. A Reviewer, if enabled, should use a different vendor from
the Worker. You can change these choices later on the **Teams** and
**Agents** pages.

## 5. Start the service

In a terminal you leave open:

```sh
mix phx.server
```

Open <http://localhost:4000>. The **Usage** page fills in as providers report
their allowances. `http://127.0.0.1:4000/health` answers `ready: true` when
everything is up. The service listens on loopback only.

## 6. Run your first task

Open a second terminal in the Shoestring checkout. The example script creates
a fresh Git repository in your temporary directory and prints its path. Its
first commit contains `calc.py`, two unit tests and `test/__init__.py`.
Both tests initially fail because `add` raises `NotImplementedError`.

```sh
demo=$(sh tools/examples/calculator.sh) && cd "$demo" &&
  shoestring do "make add() return the sum of its arguments" --test test/test_calc.py
```

1. **Plan.** The planner sends your request and tracked file names to Claude.
   This uses your Claude allowance before you see the draft. Shoestring asks
   first when it cannot confirm capacity for the call.
2. **Approve.** Answer `y` to approve exactly that plan, `n` to stop, or `e`
   to edit it. Approving starts the worker phase. Declining keeps the draft
   and ends the command.
3. **Run.** The service runs each task as a sandboxed worker in a private
   copy of your repository at `HEAD`, then runs the checks (`--test`, or ones
   it detects) on the worker's commit.
4. **Wait for you, if needed.** If a provider's remaining usage cannot be
   confirmed, Shoestring asks before the work proceeds. Claude and Codex
   workers can also request permission for a command outside their sandbox.
   opencode uses a fixed sandbox with network access.

Once the work is queued, Ctrl-C detaches the progress display. Reattach with
`shoestring follow GOAL`.

## 7. Inspect and merge the result

```sh
shoestring result GOAL          # final commit, checks, reviews, diff stat
shoestring checks GOAL          # every check run and its result
```

`result` ends with the commands to take the change:

```sh
cd "$demo"
# Run the git fetch command printed by shoestring result, then:
git diff HEAD FETCH_HEAD
git merge FETCH_HEAD
python3 -B -m unittest test/test_calc.py
```

Inspect the diff before running the merge. In the recorded calculator run,
only `calc.py` changed and both tests passed after the merge.
[Recorded result](../plans/evidence/07a-cli-work-loop/README.md#attempt-2-plan-edit-approve-sandboxed-elf-result-passed)

## 8. Next: work with a coordinator

When a change is bigger than one request, let an agent split it up:

```sh
cd ~/code/my-project
shoestring chat
```

`chat` first shows the **grant** it proposes — which models it may use, how
many tasks, how long, how many may run at once — and starts only after you
confirm. In the chat screen you talk to the coordinator; it reads your
repository (read-only) and sends EXPLORE, IMPLEMENT and REVIEW dispatches to
Shoestring. Follow them on the **Sessions** page or with
`shoestring runs list`. `/help` lists the keys; leaving the screen leaves the
work running, and `shoestring chat --session ID` reattaches.

Read [working with a coordinator](coordinator.md) before your first long
session.

## Where to go from here

- [Documentation index](README.md)
- [The CLI work loop](cli-work-loop.md): checks, cross-review and limits of
  `shoestring do`
- [Known limitations](limitations.md)
- Something wrong? [Troubleshooting](releases.md#troubleshooting) and
  [diagnostics](diagnostics.md), then
  [open an issue](https://github.com/anukin/shoestring/issues/new/choose).
