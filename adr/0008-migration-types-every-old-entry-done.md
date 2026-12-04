# Migration types every old entry `done` in one flat cut

The 2.x `upgrade_klawde` command copied every pre-v8 entry as `done`, including old `note` entries that recorded failures. It preserved serials and dates and folded a non-null `refs` value into the description untruncated. This is why a migrated log holds `done` entries with no task behind them. A per-type mapping was proposed and rejected: the old log is history, not a record to be reinterpreted, and the migration took no judgment. 3.0 ships no migration (ADR 0011).
