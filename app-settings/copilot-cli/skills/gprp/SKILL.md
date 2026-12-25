---
name: gprp
description: Merge the reviewed Azure DevOps pull requests with the "gprp" helper and then continue with the remaining work.
disable-model-invocation: true
---

"gprp" (short for "git pull request push") is a Bash function from the user's configs repository
(`~/repositories/configs/bash/commands/git.sh`). It takes one or more Azure DevOps pull request URLs
and drives each pull request until it is merged:

- If the pull request has no approval yet, it posts a "minion approve this" comment.
- It removes all reviewers from the pull request so that the "Required reviewers" branch policies
  stop blocking it. Since those policies are scoped to the repository, they can be re-enabled while
  it is waiting, so it periodically removes the reviewers again for as long as they are blocking.
- It polls the pull request and its policy evaluations. Once every blocking policy passes, it
  completes the pull request (unless auto-complete is already set).
- When it exits for any reason, it restores the required reviewer policies for the repository.
- It exits successfully once the pull request is merged. It exits with an error if the pull request
  is abandoned, has merge conflicts, fails to merge, or completes without a successful merge.

To merge more than one pull request, pass all of the URLs at once, separated by spaces. All of the
URLs are validated first, and then the pull requests are merged one at a time, in the order given:

```sh
bash -ic 'gprp https://example.com/org/project/_git/repo-a/pullrequest/123 https://example.com/org/project/_git/repo-b/pullrequest/456'
```

The function is defined in the user's interactive shell configuration, so it must be run with
`bash -ic`. It blocks until every pull request is merged, which can take a long time, so run it with
a long timeout or in async mode and wait for it to finish rather than re-running it. If it fails,
read the error, fix the underlying problem (e.g. failing checks or merge conflicts), push the fix,
and run it again for the pull requests that were not merged.

I have reviewed all of the pull request(s) that you have created and they look good. Use the "gprp"
helper to automatically merge them. Then, continue with the remaining work.
