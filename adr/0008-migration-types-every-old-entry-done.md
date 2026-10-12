# Migration types every old entry `done` in one flat cut

`/upgrade_klawde` copies every pre-v8 entry as `done`, including old `note` entries that recorded failures, preserving serials and dates and folding a non-null `refs` value into the description untruncated. A per-type mapping was proposed and rejected: the old log is history, not a record to be reinterpreted, and the migration takes no judgment.
