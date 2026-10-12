# `guidelines.md` is the user's file: installed once, never upgraded, never imported

The code rules left the contract for `guidelines.md`, so the contract holds harness mechanics and honesty only. `setup.sh` writes the file once and `upgrade.sh` never writes it, not even when it is absent, because deleting it is how a user turns the rules off and an upgrade must not undo that. The contract does not import it, since an import would load it whether or not the user wants it; the commands read it only when it is present, and `/klawde` says nothing when it is gone.
