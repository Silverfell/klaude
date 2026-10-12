# CLAUDE.md

This repo is the source of Klawde, a session harness for Claude Code and Codex. There is no application code here. Everything under `skills/` ships in the plugin; everything under `template/` is written into user projects by `setup.sh` and `upgrade.sh`.

## Layout

- `skills/<name>/`: one folder per command (`klawde`, `close`, `upgrade_klawde`, `interrogate`, `survey`), each holding `SKILL.md` and `agents/openai.yaml` (the Codex sidecar). Siblings: `skills/klawde/changes-schema.sql`, the schema of `changes.db`, whose triggers make `entries` append-only and immutable and bound both tables' text, so changing them changes the contract; `skills/survey/survey-report.md` and `skills/survey/survey-design.md`, the survey's references.
- `template/contract.md`: the contract, installed by the scripts as a marked block inside the project's `CLAUDE.md` and/or `AGENTS.md`. It governs sessions in those projects, not in this repo. Harness mechanics and honesty only.
- `template/guidelines.md`: the code rules. `setup.sh` writes it once; `upgrade.sh` never does, not even when it is absent.
- `template/klawde-sql.md`: the forms for reading and writing `changes.db`. Harness-owned: `setup.sh` writes it, `upgrade.sh` overwrites it.
- `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`: the plugin and marketplace manifests, read by both harnesses. `plugin.json`'s `version` is the single version source.
- `scripts/check.sh`: enforces the rules below. `scripts/known-contracts.sh`: regenerates the list of hashes of every pre-2.0 shipped contract, by which the scripts recognize a legacy install. `scripts/dry-install.sh`: runs the installers in a scratch repository and lists what they wrote.
- `adr/`: the reasons behind choices that look like defects. Not shipped. Read the relevant record before reversing a choice.
- `setup.sh`: first-time install, run from the target project directory. `upgrade.sh`: re-stamps an existing install; files only, no database work. `lib.sh`: functions shared by both, sourced after each resolves its own directory.
- `README.MD`: user documentation.
- `.claude/CLAUDE.md`: these rules. They sit under `.claude/`, not at the repo root, because the repo root is the plugin root and `claude plugin validate . --strict` fails on a `CLAUDE.md` there.

## Rules

- Editing `skills/` or `template/` changes what every user installs. Keep `README.MD` and both scripts consistent with them.
- Ownership: a file the contract must reach mid-session is installed into the project by the scripts; a file only a protocol reaches ships in the plugin beside its skill.
- One `SKILL.md` ships to both harnesses, so skill and contract text is harness-neutral:
  - name a command as "the `klawde` command", never in a slash or dollar form;
  - name a sibling file by its bare relative name, and a project file by its root-relative name;
  - `CLAUDE.md` and `AGENTS.md` appear in skill text only in the contract-version grep line;
  - never name `.claude/` or `.agents/`.
- Versions: `plugin.json`'s `version` is the single source, and its major is the contract version. Any change to `template/contract.md` bumps the major and the contract-version grep literal in all five skills, which `scripts/check.sh` keeps equal to the major. The schema's `PRAGMA user_version` is separate: skills read it from the schema file at run time and carry no schema number. A schema change bumps the `PRAGMA` and updates the migration in `skills/upgrade_klawde/SKILL.md`. The whole schema file is one transaction with the `PRAGMA` set last, so a failed creation leaves version 0 (ADR 0011).
- `upgrade.sh` writes harness files and the `upgrade_klawde` command migrates records; neither does the other's job. The migration is the single exception to the log's immutability, and it rewrites a log once (ADR 0011).
- Every `SKILL.md` stays under 7,500 bytes: Codex truncates a plugin skill body at 8,000. Keep one-time material (migration notes, history) in `README.MD` or the `upgrade.sh` output.
- No symlinks under `skills/`: both harnesses drop them when installing a plugin.
- The three records hold facts, never the model's guesses: the brief says what is true now, the log says what happened, a task says what the user approved. Judge a template change by two tests: does it move admission out of the model's own opinion (to the user's word, or to something the database measures), and does it remove a prompt to write on a schedule (ADR 0001).
- Enforce in the schema what the database can enforce; delete what it cannot rather than write a rule (ADR 0002).
- The templates carry placeholder forms, never examples; the model copies examples instead of looking at the project (ADR 0014).
- The entry command is named `klawde`, not `init`, to avoid Claude Code's built-in `/init` (ADR 0015).
- `upgrade.sh` never writes `guidelines.md`, not even when it is absent: deleting it is how a user turns those rules off (ADR 0010).
- This repo does not use `BRIEFING.md`, `guidelines.md` or a `changes.db` itself; those live in target projects.
- The harness requires the `sqlite3` CLI; both scripts check for it upfront.
- Run `scripts/check.sh` after any change, and `scripts/dry-install.sh` after a change to `setup.sh`, `upgrade.sh` or `lib.sh`.
