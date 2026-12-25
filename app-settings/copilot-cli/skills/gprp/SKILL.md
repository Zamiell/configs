---
name: gprp
description: Merge the reviewed Azure DevOps pull requests with the "gprp" helper and then continue with the remaining work.
disable-model-invocation: true
---

"gprp" is a Bash helper that bypasses the required reviewers of one or more Azure DevOps pull requests, waits for their checks to pass, and merges them. It is defined in the user's interactive shell, so it must be run with `bash -ic`. Pass all of the pull request URLs to a single invocation, separated by spaces:

```sh
bash -ic 'gprp <pull-request-url-1> <pull-request-url-2>'
```

It blocks until every pull request is merged, which can take a long time, so wait for it to finish rather than re-running it. If it fails, fix the problem, push the fix, and run it again for the pull requests that were not merged.

Now that you know what "gprp" does: I have reviewed the pull request(s) that you have created in your last turn and they look good. Use the "gprp" helper to automatically merge them. Then, continue with any remaining work.
