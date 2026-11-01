# `kleanup` joins the contract's Commands list at the next contract change

Any change to `template/contract.md` bumps the major and the version literal in all six skills. `kleanup` runs only when the user invokes it and carries its own instructions, so the missing line changes no behavior and does not justify a contract change of its own. The next contract change adds the line.
