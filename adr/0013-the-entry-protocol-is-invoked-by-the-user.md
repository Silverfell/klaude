# The entry protocol is invoked by the user; nothing starts it automatically

`/klawde` is a deliberate act, and no SessionStart hook or injected prompt runs it. A session that forgot it is covered by the contract's records-missing rule: read-only questions are answered, one small edit may proceed with a note to run `/klawde`, and larger work waits for the user to run it.
