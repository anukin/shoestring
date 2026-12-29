# Iteration 21: swarms

**Status:** proposed. Package A (coordinator instructions) is in this
change; packages B and C are not implemented.
**Hard dependencies:** iterations 7 (fan-out and reservations), 8 (checks and
cross-review), 14 (coordinator and dispatches), 16 (lessons, `after`, batch
IMPLEMENT) and 18 (separate dispatches side by side).
**Replaces:** the "Arbitrary swarm/recursive agent creation" exclusion in
[iteration 7](07-multi-elf.md#out-of-scope), for the bounded form described
here only. Recursive agent creation stays out of scope.

## Mission

Let several agents work on one job together. Today a coordinator splits work
and Shoestring runs each piece as an isolated Elf, but Elves never learn what
other Elves found: every finding passes through the coordinator's next brief,
by hand. A swarm runs the job in rounds around a shared, durable **board**:
scouts explore and post findings, the person approves a plan drawn from the
board, workers build it and post what they learned, another vendor reviews,
and the next round starts from what is still open.

Shoestring stays a supervisor. The board is records in its database, not a
channel between processes; the rounds are a state machine in code; models
only scout, plan, build and review.

## Current state

REPO-INSPECTION at `e5305af`:

- A coordinator dispatches EXPLORE, IMPLEMENT and REVIEW
  (`lib/shoestring/coordinator/tools.ex`). EXPLOREs run side by side up to the
  grant's `max_parallel` (`Shoestring.Dispatches.usage/1`); IMPLEMENTs up to
  Settings' parallel tasks, at most 8 (`Shoestring.Cobbler.Parallelism`).
- Batches of 2 to 8 IMPLEMENT tasks on separate files merge into one commit;
  `after` chains dependent work (`docs/coordinator.md`).
- A worker receives its own brief, contract and repository snapshot, never
  another worker's report or transcript (`docs/coordinator.md`, "Context
  between agents"). Claude workers launch with no MCP servers
  (`lib/shoestring/dispatches/explore/claude_headless.ex`); tool tokens are
  issued only to coordinator conversations
  (`lib/shoestring/coordinator/tool_tokens.ex`).
- Lessons are the one channel from a worker to later work: an IMPLEMENT
  writes `.shoestring/lessons.md`, an EXPLORE or REVIEW returns `lessons`,
  and `Shoestring.Lessons.Harvest` reads them once the dispatch settles.

## Locked decisions

- **Workers read the board when they start and post when they finish.** No
  live channel: Elves have no network, opencode's sandbox takes no extra
  folders, and a one-shot headless run has no point at which to read a board
  mid-turn. This matches the coordinator, which is never sent a message
  mid-turn.
- **The person approves every round's plan.** A swarm never dispatches an
  IMPLEMENT from a plan the person has not approved in that round. The grant
  bounds models, dispatches, parallelism and time as for any session.
- **The board is canonical state in SQLite.** Posts are append-only, ordered,
  redacted and bounded. Process memory (a driver's state, an ETS cache) is
  never the only copy.
- **No supervisor restart re-runs work.** Elves stay `:temporary` and their
  supervisors `:transient`, as today. A driver that crashes is restarted and
  rebuilds from the database; it never relaunches a worker on its own.
- **A post is data, never an instruction.** One worker's post reaches another
  worker's brief, so it is a prompt-injection path between workers. Posts go
  into briefs under a labelled "Findings from other workers" block, after
  redaction and within a size limit, and cite files that the checks and the
  reviewer can verify.

## Packages

### A. Coordinator instructions (this change)

A "Swarms" section in `priv/coordinator/conversation.md` (chat screen) and
`priv/coordinator/instructions.md` (`chat --external`). The coordinator runs
rounds with the tools it already has: two to four EXPLORE scouts with
separate angles, a merged list of findings, the person's go-ahead, a batch
IMPLEMENT with findings in its briefs, cross-vendor review, and the next
round from what is left. The coordinator is the board.

No code changes. It proves the round structure and shows what the board must
hold before any schema is fixed.

### B. The board

| Change | Where |
| --- | --- |
| `board_posts` table: id, session, round, source dispatch, origin key, kind (`finding`, `proposal`, `question`, `followup`, `done`), text, cited paths, inserted_at; unique on (source dispatch, origin key) | `priv/repo/migrations/` |
| Post, list, and select-for-brief; redaction via `Shoestring.Trajectory.Redaction`; limits per post, per source and per brief | new `Shoestring.Board` |
| Harvest at settle: an IMPLEMENT's `.shoestring/board.md` (excluded from its commits, like `lessons.md`) and a `board` field in EXPLORE and REVIEW reports | `Shoestring.Lessons.Harvest` pattern; `Shoestring.Dispatches.Explore.schema/1` |
| Brief block: posts that cite the task's `files`, newest first, under "Findings from other workers" | `Shoestring.Dispatches` brief assembly, beside `Shoestring.Lessons.brief_block/1` |
| `board_read` and `board_post` coordinator tools, bound to the token's session | `Shoestring.Coordinator.Tools` |
| Live updates on `Shoestring.PubSub` for the Sessions page and the chat screen | `Shoestring.Board`, `ShoestringWeb` |

Rough size: one migration, one module of a few hundred lines, small edits to
harvest, the explore schema and brief assembly, and hermetic tests with
`Shoestring.Harness.Fake`.

### C. `shoestring swarm`

```sh
shoestring swarm "move the app to Elixir 1.19" --scouts 4 --rounds 3 \
  --test test/ [--team builder]
```

1. **Grant.** Shows the grant it proposes, as `shoestring chat` does, and
   starts only on the person's `y`.
2. **Scouts.** A planner call picks one angle per scout; Shoestring dispatches
   the EXPLOREs. Their reports post to the board.
3. **Plan.** A planner call reads the board and drafts an ordinary plan
   (`Shoestring.Cobbler.PlanContract`: tasks, files, dependencies, gates). The
   person approves the exact revision, as in `shoestring do`.
4. **Build.** The plan runs on existing fan-out; each brief carries the board
   posts for its files; workers post back.
5. **Review.** Cross-vendor review of the merged commit posts its findings.
6. **Next round or stop.** Open `followup`, `question` and blocking review
   posts start the next round at step 3. The swarm stops when the checks pass
   with nothing open, at `--rounds`, when the grant runs out, or when a step
   needs the person.

The result is one verified commit to take; the board stays as the record of
why each change was made.

**Driver.** One process per active swarm under a `DynamicSupervisor`, found
through a `Registry` by swarm id (the shape of `Conversations.Supervisor`
and `Conversations.Registry`). It holds no state the database lacks. Oban
jobs and a reconciler wake it when a dispatch settles (as `after` chains and
wakeups do today), so a service restart resumes a swarm without re-running
any step.

| Change | Where |
| --- | --- |
| Swarm record (session, goal, round, state, limits) and its events | migration; new `Shoestring.Swarms` |
| Driver, supervisor, registry, settle job and reconciler | new `Shoestring.Swarms.Driver`; `Shoestring.Application` |
| Command and its mix task | new `Shoestring.CLI.Commands.Swarm`; `lib/mix/tasks/shoestring.swarm.ex` |
| Swarm view: rounds, board, waiting approvals | Sessions page |

A cheaper first step is `shoestring chat --swarm`: the chat coordinator,
started with package A's instructions foremost and B's board tools, runs the
same rounds with no driver.

## Acceptance gate

- Every round's IMPLEMENTs come from a plan revision the person approved in
  that round; no swarm path approves a plan as `grant:`.
- Grant limits bound scouts, builders and reviewers together; a refused
  dispatch stops the round and says which limit.
- Restarting the service mid-round neither duplicates nor loses a dispatch,
  post or approval (hermetic test with `Shoestring.Harness.Fake`).
- Posts are redacted, bounded, appear only in their own session's briefs and
  are labelled as data there.
- A worker's post that names an instruction does not change the next
  worker's contract, files or checks.

## Out of scope

- Live messaging between running workers.
- Workers that dispatch other workers, or grants created by agents.
- Sharing a board across sessions or repositories (lessons already cover
  durable repository rules).
- Automatic merges into the person's checkout.
