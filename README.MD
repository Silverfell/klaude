# Klawde

Klawde is a small session harness for Claude Code and Codex. It gives a project three records — a four-field primer, an immutable log of what happened, and a table of approved work that is not finished — and five commands built around them.

## What it does

- **Forces an explicit session start.** The `klawde` command reads the records before any work begins, and creates them the first time.
- **Keeps a primer.** `BRIEFING.md` holds four fields saying what this project is and how it is built, and nothing else.
- **Keeps an immutable log.** `changes.db` records what happened, in three types. Entries are never edited, deleted or renumbered; the database enforces it.
- **Keeps a task table.** `tasks` holds the work you approved that is not finished, and only that.
- **Interviews and surveys on request.** `interrogate` questions a plan until nothing in it is assumed; `survey` looks for shallow modules worth deepening and reports them outside the project. Neither writes a record without your word.
- **Cleans up prose on request.** `kleanup` cuts history, scrapbooking and needless detail from the documentation and code comments, and leaves the diff for you to keep or undo.

## Installation

Two steps. A script copies the commands, the contract and the reference files into your project.

### 1. Run setup.sh

Clone this repo somewhere local, move into your project, and run the setup script. It asks which target to install for; a flag skips the prompt:

```bash
git clone https://github.com/Silverfell/klaude.git
cd /path/to/your/project
/path/to/klaude/setup.sh            # prompts: [1] claude [2] codex [3] both
/path/to/klaude/setup.sh --claude   # Claude Code: CLAUDE.md and .claude/skills/
/path/to/klaude/setup.sh --codex    # Codex: AGENTS.md and .agents/skills/
/path/to/klaude/setup.sh --both     # both
/path/to/klaude/setup.sh --insert   # add the block to an existing file of yours without asking
/path/to/klaude/setup.sh --replace-legacy  # replace an edited pre-2.0 contract without asking
```

It writes into the project:

- the klawde contract, as a block between `<!-- klawde:begin v<major> -->` and `<!-- klawde:end -->`, where `<major>` is the major version in this repo's `VERSION` file, into `CLAUDE.md` (Claude Code) and/or `AGENTS.md` (Codex). The block is identical in both files.
- the five command folders, into `.claude/skills/` and/or `.agents/skills/`. The `klawde` folder also holds `protocol.sh`, the script that runs the commands' mechanical steps: checks, counts, file lists and opening the survey report. The folders are klawde's, and `upgrade.sh` replaces them, so rules of your own belong below the block or in `guidelines.md`. When different copies are already there, setup asks before replacing them.
- `guidelines.md`. It is yours from then on; when one already exists and differs, setup asks before overwriting it.
- `klawde-records.sh`, the script every write to the log and the tasks goes through.

When `CLAUDE.md` or `AGENTS.md` already exists and is yours, setup asks before touching it; on yes, it backs the file up beside itself as `<file>.bak.<timestamp>`, puts the klawde block at the top, and leaves your content below it, unchanged. A whole-file klawde contract from before 2.0 is replaced by the block, with a backup beside it; one you added lines to is replaced only after you confirm, and your lines stay in the backup. Say no to either question and the file is left as it was, and the commands stop until it carries the block.

Setup checks every destination before writing anything, and stops if a prompt is reached with stdin closed, so pass the flags for unattended runs. It does not create the records: the `klawde` command does that on its first run.

### 2. Restart and run the entry command

Restart any open session in the project, since commands and the contract load at session start, then run the `klawde` command. Commands are typed `/klawde` in Claude Code and `$klawde` in Codex; the same goes for the other four (`/close` and `$close`, and so on).

## The commands

### `klawde`

Run it at the start of every session. (The name avoids colliding with Claude Code's built-in `/init`.) It checks that the contract matches the commands, creates the records if they are missing, checks the log's schema version, reads the brief and `guidelines.md` if it is there, then reads the last five entries and the open tasks without printing them. It prints a one-sentence brief, the open task count and the git dirty state, and summarizes nothing.

### `close`

Run it at the end of a session, or mid-session as a checkpoint. It is a sweep, not a reconstruction: it logs finished work that was not logged as it happened, closes any completed task that still has a row, updates any brief field whose fact changed, and reports the new serials and the open task count. When a record is missing it stops and sends you to the `klawde` command.

### `interrogate`

Run it on a plan, a decision or an idea, or with nothing to take the one under discussion. It interviews you in rounds: each round opens with a numbered preview of its questions, then asks them one at a time, each with a recommended answer worded so "yes" accepts it. Facts it looks up itself in the code, the records and command output; only decisions are asked of you. It ends when nothing is left assumed and you confirm the list of settled decisions. Then it proposes each line worth keeping as the exact text with its home — a `Key decisions` line, a task, or a `decided` entry — and writes only what you approve. "Nothing to record" is a normal outcome. It builds nothing, and it runs only when you invoke it.

### `survey`

Run it in a spare moment, or before a big change with the change named. It looks for shallow modules that could become deep ones: one exploration subagent per hot spot (or per area you name), each candidate kept only if it passes the deletion test. The report is an HTML page in your OS temp directory, never in the project, with a before-and-after diagram and a strength badge per candidate; it opens in your browser and its path is printed. Then it stops and asks which candidate to explore, and interviews you through that one as `interrogate` does, offering to design the interface twice when its shape is the open question. Approved work becomes a task on your word; a rejected candidate becomes a `Key decisions` line only if you say it is a standing directive. One candidate per survey; zero candidates is a valid report.

### `kleanup`

Run it when the documentation and code comments have filled up with stories, naming paths or an area, or nothing for the whole tree. It cuts history (how something came to be, rather than what it is), scrapbooking (working notes, pasted output, commented-out code) and needless detail (text that is true but changes nothing for a reader). A fact inside such a passage stays, in the present tense, and only the story around it goes. Running the command is your approval: there is no review step, and it needs a clean git tree so every cut is recoverable. It leaves executable code, open-work markers such as `TODO`, decision records, changelogs, release notes, the records, `guidelines.md`, `klawde-records.sh`, the klawde command folders, the klawde block and klawde's `.bak` backups alone, and anything it is unsure about stays. A statement the code contradicts stays too, and is reported. It ends with measured counts and the list of deleted files, and leaves the diff uncommitted: commit it to keep it, or undo all of it with `git restore -- . ':!changes.db' ':!BRIEFING.md'`, which leaves the records as they are.

## The records

### `BRIEFING.md`

A primer: not a design document, not a scratchpad, not a history. Four fields, one line each:

- `Purpose` — what the project is.
- `Scope` — what it is supposed to do. This changes often, especially early.
- `Key decisions` — architectural directives: what technology, used in what way, agreed between you and the agent.
- `Areas` — the project's parts, at an architectural level.

It holds what is true now, in the present tense. There is no size limit and no checker; you read it now and then and say what to fix. A change is never silent: what you said is written and stated back to you, and what the agent derived is proposed as an exact line and written only once you answer.

### `changes.db`

A SQLite database in the project root, committed like any other project file, holding two tables.

`entries` is the log: append-only and immutable, enforced by triggers, one line of at most 600 characters each. An `UPDATE` or `DELETE` aborts, and so does a reused serial or one below the maximum. Three types:

- `decided` — a choice you made that the code, its comments and the docs do not already show.
- `done` — an approved task was completed and verified.
- `changed` — anything else: direction, a patch, an edited value, added content.

Not everything is logged; the code and its documentation carry most of it. A session reads the last five entries and stops. Older history is queried when a question calls for it, never skimmed for background, and nothing is ever pruned.

`tasks` is approved, unfinished work: `id`, `date`, `task`, one line each, no priority and no ordering. A row appears when you approve work and is deleted when that work is done or abandoned; a completed one becomes a `done` entry that starts with the task's id (`#<id>: `), written in the same transaction that deletes the row, and that is the only way a `done` entry is written. The agent may edit a row's text as it learns more, and says so. A defect it finds is reported in conversation and becomes a row only if you want it fixed.

Both tables render through a view, so a read is one command:

```sh
sqlite3 -readonly changes.db "SELECT line FROM log_lines ORDER BY serial DESC LIMIT 5;"
```

### `guidelines.md`

How code is written in this project: deviation labels, the core code rules, scope and communication, code and code craft, tools, architecture, reviews, decision rules and verification. It ships with klawde's defaults and is yours from that moment. `upgrade.sh` never writes it, not even when it is absent: deleting the file is how you turn those rules off. The commands read it when it is there and say nothing when it is gone.

### `klawde-records.sh`

The script the agent uses for every write to `changes.db`: it appends entries, adds and edits tasks, completes a task (writing its `done` entry, prefixed with the task's id, and deleting the row in one transaction), and drops a task. The agent passes text on stdin and the script does the SQL quoting. It prints the identifier the database assigned, and when a write fails, or a task id does not exist, it writes nothing and exits 1. Reads stay plain `sqlite3 -readonly` queries. It belongs to the harness: `setup.sh` writes it, `upgrade.sh` overwrites it. Do not edit it. When it is missing, the agent writes nothing and says so; `upgrade.sh` restores it.

## Upgrading

Update your checkout of this repo and, from the project directory, run the upgrade script:

```bash
git -C /path/to/klaude pull
/path/to/klaude/upgrade.sh                  # detects the install, then prompts
/path/to/klaude/upgrade.sh --claude         # force Claude Code
/path/to/klaude/upgrade.sh --codex          # force Codex
/path/to/klaude/upgrade.sh --both           # force both files
/path/to/klaude/upgrade.sh --backup         # back up what it overwrites, without asking
/path/to/klaude/upgrade.sh --no-backup      # skip the backup prompt, create no .bak files
/path/to/klaude/upgrade.sh --replace-legacy # replace an edited pre-2.0 contract without asking
/path/to/klaude/upgrade.sh --insert         # add the block to a file of yours without asking
```

It re-stamps the klawde block in `CLAUDE.md` and/or `AGENTS.md`, overwrites `klawde-records.sh`, replaces the five command folders, and removes what earlier versions left: the command files and schema copies of a pre-2.0 install, and the `upgrade_klawde` folder of a 2.x install. It removes `klawde-sql.md` once no contract in the project is older than this version, since a 2.x contract still uses it. Upgrade both harnesses of a two-harness project together: on a 2.x side left behind, the `klawde` and `close` commands keep working, but `interrogate`, `survey` and `kleanup` stop until it is upgraded too. It backs up what it overwrites when you say so, and always when it replaces a whole pre-2.0 contract. A command folder it replaces is saved to `.claude/skills.bak.<timestamp>/` or `.agents/skills.bak.<timestamp>/`, outside `skills/` so it does not load as a second copy of the command. A pre-2.0 contract you added lines to is replaced only after you confirm, and your lines stay in the backup. It touches no record: `changes.db`, `BRIEFING.md` and `guidelines.md` are left as they are.

Then start a session and run the `klawde` command.

From 2.x, nothing in the records changes and `upgrade.sh` is the whole upgrade. Your `guidelines.md` is not rewritten; when it differs from klawde's current defaults, `upgrade.sh` says so and prints the `diff` command that compares them. If its Core rule 2 names `klawde-sql.md`, change that to `klawde-records.sh` (upgrade.sh says so when it does).

A log older than schema v8 (klawde before 2.0) needs klawde 2.2's migration first, since this version ships none: in your klawde checkout, check out commit `08b2a16`, run its `upgrade.sh` and then its `upgrade_klawde` command in a session, then upgrade to this version. `upgrade.sh` refuses such a log and changes nothing.

Edit `CLAUDE.md` and `AGENTS.md` outside the klawde markers. Anything between them, and anything in the command folders, is overwritten on every upgrade; rules of your own belong below the block or in `guidelines.md`.

## It's working if

- `BRIEFING.md` is still four lines after weeks. A field changed only when you said so, and the reply showed the new line.
- `Session closed.` is followed by `changes.db: none` more often than not.
- `Tasks: N open` matches the work you approved and have not finished; there is no row you do not recognize.
- The last five log lines read as things you remember happening; none describes a doubt, an idea or a plan.
- The `klawde` command prints four lines and stops; the session starts with your instruction.
- After `survey`, `git status` shows nothing new; the only new file is the report in your temp directory.
- After `kleanup`, the diff is mostly deletions, touches only comments and documents, and leaves `changes.db` and `BRIEFING.md` out.
- An `interrogate` session ended with you deciding; a question you could not answer became a lookup or stayed open, not a line in a record.
- `sqlite3 -readonly changes.db "SELECT count(*) FROM entries"` grows by a handful per session, not dozens.

## Requirements

- bash, and the `sqlite3` CLI on your PATH. Both are preinstalled on macOS; `sqlite3` is packaged on every mainstream Linux distribution.
- For `survey` reports, a browser with a network connection: the page loads two scripts from a CDN. Ask for an offline report and you get one with no scripts.
- For `kleanup`, a git repository with a clean tree.
