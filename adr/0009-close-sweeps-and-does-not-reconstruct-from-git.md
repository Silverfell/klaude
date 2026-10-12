# `/close` sweeps; it does not reconstruct the session from git

`/close` logs what the model knows it finished and did not log, closes any completed task that still has a row, and updates brief fields whose fact changed; it runs no `git status`, `git diff` or `git log`. Tasks are logged the moment they complete, so the end-of-session sweep carries little, and a git reconstruction would invite the model to narrate work it never recorded.
