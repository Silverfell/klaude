---
name: close
description: Close a klawde session. Logs finished work, deletes completed tasks, updates a brief field whose fact changed.
disable-model-invocation: true
---

# close: Session Close Protocol

Persist state at session end or as a mid-session checkpoint. Sweep only: the conversation is the source, with no git reconstruction. The contract's The log, Tasks, The brief and Writing to the records sections define the shared rules; writes go through `klawde-records.sh` at the project root.

Commands run at the project root, where the project files are (BRIEFING.md, changes.db, klawde-records.sh). `<skill>` is the full path of the folder holding this file; replace it in every command.

## Steps

1. Run the close checks:

```sh
bash <skill>/../klawde/protocol.sh close-begin
```

   A non-zero exit: print its message and stop. Otherwise it prints `last: <serial>`, the last five entries and the open tasks; keep the serial for step 4. Read `BRIEFING.md` completely.

2. **Sweep.** Anything finished and verified this session and still absent from the log gets its entry now, under the contract's three types. An approved task completed this session that is still among the open tasks gets `task done <id>`. When nothing qualifies, write nothing. Done when every finished and verified piece of this session's work has an entry and no completed task is still open.

3. **Brief.** Update a field only where this session changed the fact it states, under the contract's write rules. Done when every field states what is true now and every proposed edit has an answer or stays unwritten.

4. Measure what changed, with the serial from step 1:

```sh
bash <skill>/../klawde/protocol.sh close-end <serial>
```

5. Output this format, then stop:

```
Session closed.
<the changes.db: line step 4 printed>
<the Tasks: line step 4 printed>
BRIEFING.md: <updated: <field>: "<the new line>" | unchanged>
```

   When nothing changed, the block is the whole reply.
