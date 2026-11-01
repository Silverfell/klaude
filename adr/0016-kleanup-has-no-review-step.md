# `kleanup` has no review step; running it is the approval

ADR 0001 governs what enters the three records, and documentation and comments are not records. A sweep that asks for approval by class or by passage costs about what reviewing by hand costs, so the command applies its cuts at once. Its safety comes from a clean git tree, the rule that doubt keeps a passage, its verify step, and an uncommitted diff the user can keep or undo.
