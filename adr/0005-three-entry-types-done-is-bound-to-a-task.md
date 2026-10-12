# Three entry types; `done` names a task row and is written in the transaction that deletes it

Six old types collapsed to `decided`, `done` and `changed`; `done` is reserved for an approved task completed and verified, and work with no task behind it is `changed`, however small. Completion writes the `done` entry and deletes the row in one transaction at that moment, because two separate writes can leave the work logged with its task still open, which `/close` would then log a second time. Not every decision is logged: the code, its comments and the documentation carry most of them.
