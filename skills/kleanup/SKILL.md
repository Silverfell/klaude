---
name: kleanup
description: Cut history, scrapbooking and needless detail from the documentation and code comments. Changes prose only, leaves the records alone, and leaves the diff uncommitted.
argument-hint: "<paths or area; empty for the whole tree>"
disable-model-invocation: true
---

# kleanup: Text Sweep

Documentation and comments state what is true now. How a thing came to be belongs to git and the log. Find the text that breaks this and cut it. Running this command is the approval: there is no review step, and git is the undo. This command changes no executable line, writes no record and commits nothing.

Commands run at the project root. `<skill>` is the full path of the folder holding this file; replace it in every command.

## Classes

Judge each passage against the current code, by what it is about and never by the words it uses.

- **History**: about an event, not a state: how this came to be, what it replaced, what was tried, who or when.
- **Scrapbook**: raw material rather than documentation: working notes, thinking aloud, pasted output, commented-out code.
- **Detail**: true now, but it changes nothing for a reader: it repeats the adjacent code, repeats a fact stated elsewhere, or nobody using or changing this would act differently without it.

## What stays

- A fact inside a flagged passage. A reason, limit or warning that still holds stays where it is, in the present tense, and only the story around it goes. A reduction only cuts; it adds no claim. A decision carried by a comment stays carried.
- The records and harness files: `BRIEFING.md`, `changes.db`, `guidelines.md`, `klawde-records.sh`, the klawde command folders, the marked klawde contract block wherever it sits, and klawde's backups: `<file>.bak.<timestamp>` files and `skills.bak.<timestamp>` folders.
- Documents whose purpose is history: decision records, changelogs, release notes.
- Text a tool or a rule reads: pragmas, directives, shebangs, `TYPE:` and `REASON:` labels, license text, documentation examples that run.
- Markers of open work. Whether they are worth doing is the user's call, not this command's.
- Generated, vendored and fixture files.
- Anything you are unsure about. Doubt keeps the passage.

A cut passage leaves the tree. It is never moved to another file.

## Steps

1. **Preconditions**, before anything else:

```sh
bash <skill>/../klawde/protocol.sh gate --records --clean-tree
```

   A non-zero exit: print its message and stop. Read `BRIEFING.md` completely, and `guidelines.md` if it exists. Done when the gate passed and the `Areas` and `Key decisions` lines are in context.

2. **Scope.** Paths given with the command win; for an area, pass its paths; otherwise the whole tree:

```sh
bash <skill>/../klawde/protocol.sh kleanup-scope <paths, or nothing>
```

   It lists the tracked text files outside the records, harness files and klawde's backups, then `Files: <N>`. Drop the files the rest of What stays exempts, and state the remaining count in one line. Done when the scope is a list of files with a count.

3. **Sweep by subagent.** Dispatch one subagent per area, in parallel, and wait for all of them. Each brief carries, verbatim: the Classes and What stays sections; the `Key decisions` line; the area's files; the instruction to read every file whole and change nothing; and this return form, starting with the files read, then one block per candidate:

```
Read: <paths>

File: <path>
Lines: <start>-<end>
Class: <history | scrapbook | detail>
Action: <cut | reduce | delete file>
Keeps: <the sentence that remains | nothing>
```

   Zero candidates is a valid return. Where the harness offers no subagents, do this inline in the same form. Done when every file in scope appears under some `Read:`.

4. **Judge.** Read each candidate in its file and drop any that What stays protects. Check every `Keeps` sentence against the code: when you cannot tell, the passage stays; when the code contradicts it, the passage stays and joins the `Reported` list, because a wrong statement is a defect and not this command's to fix. Zero remaining candidates goes to step 7. Done when every candidate is confirmed, dropped or reported.

5. **Apply.** Make the confirmed cuts, in place. A removed file or heading leaves no dangling reference: search the tracked files for its name, and cut or repoint each hit. Done when every confirmed candidate is applied.

6. **Verify.** Read the diff of every changed file: in a source file every changed line is a comment, and every reduction matches its `Keeps` sentence. A file that fails is restored with `git restore -- <path>` and joins `Reported`. Then measure:

```sh
bash <skill>/../klawde/protocol.sh kleanup-verify
```

   It unstages whatever is staged, then restores every file that grew, is binary, is a harness file or a klawde backup, or had its klawde block changed, and prints `Restored`, `Records changed`, `Untracked`, `Diff` and `Deleted files`; every entry it names joins `Reported`. Then run the project's own lint, build and test commands. Done when the measurement is printed and the commands have run.

7. Output this format, then stop:

```
Kleanup complete.
Read: <N> of <N> files
Applied: <N> (<N> history, <N> scrapbook, <N> detail)
Deleted files: <the Deleted files: value step 6 printed>
Diff: <the Diff: value step 6 printed>
Checks: <the command run and its last output line | none, because X>
Reported: <one line per wrong statement, restored file, changed record or untracked file | none>
```

   Every number comes from command output or the candidate list. The diff stays uncommitted: commit it to keep it, or run `git restore -- . ':!changes.db' ':!BRIEFING.md'` to undo all of it and leave the records as they are. The `close` command logs the work.
