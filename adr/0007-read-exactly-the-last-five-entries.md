# Exactly the last five entries are read at session start, and the log has no ceiling

`/klawde` reads the last five entries and the open tasks into context without printing them, prints only the measured count of open tasks, and reaches older history only by a targeted query for a specific question. Nothing is pruned, summarized or dumped for background, because the log is a record of what happened rather than context to be managed.
