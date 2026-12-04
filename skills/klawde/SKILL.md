---
name: klawde
description: Start a klawde session. Reads the brief, the last five log entries and the open tasks, creating the records on first run.
disable-model-invocation: true
---

# klawde: Entry Protocol

Run at session start. Complete this protocol before any other task, then stop. The contract's Records, The log, Tasks, The brief and Writing to the records sections define the shared rules.

Commands run at the project root, where the project files are (BRIEFING.md, changes.db, guidelines.md, klawde-records.sh). `<skill>` is the full path of the folder holding this file; replace it in every command.

## Steps

1. Run the entry checks:

```sh
bash <skill>/protocol.sh start
```

   A non-zero exit: print its message and stop. Otherwise it has checked the contract and the log's schema version, created any missing record, and printed the brief's state, the open task count, the git state, the last five entries and the open tasks. A `changes.db` it created is committed like any other project file, never added to `.gitignore`.

2. Read `BRIEFING.md` completely. Read `guidelines.md` if it exists; if it does not, say nothing about it.

3. If step 1 printed `Purpose empty` or `Scope empty`, ask "What is this project's purpose and scope?", wait for the answer, and write it before continuing. An answer the user already gave this session is used as given. Done when both fields hold a line the user gave.

4. Output this format, then stop:

```
OK. Ready.
BRIEFING.md: <one sentence: what this project is and what it is for>
<the Tasks: line step 1 printed>
<the Dirty: line step 1 printed>
```

Print nothing else from the log or the tasks.
