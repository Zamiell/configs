# `configs` Repository Agent Instructions

- This is an open source Git repository for my personal configs.
- Run "lint.sh" after modifying any file.
- Before finishing, review `git diff` and make sure that every comment still sits directly above the code that it describes.
- Bash silently ignores `set -e` inside a function that is called from `||`, `&&`, `if`, `!`, or `$(...) ||`, even if the function sets it again. Only call a function that way if it checks each of its own failures explicitly (or only returns true or false), and then silence ShellCheck SC2310 on that line. Never silence SC2310 for a function that relies on `set -e`.
- Only write code with normal ASCII characters. Never use emojis in your code.
- Never put pointless comments in your code. You should be writing easy to read code, making comments superfluous.
- Automatically commit and push to main when doing a change.
- Each commit should do one thing. Split unrelated changes into separate commits.
- After pushing, run `git status` and confirm that the working tree is clean before reporting what was committed.
- After pushing, include a GitHub link to the pushed commit in your response.
- Do not document new features in the "README.md" unless explicitly asked to.
- Do not use Git worktrees. Make all changes directly in the main checkout so that they are picked up by my shell and are visible with `git diff`. If you find yourself running inside of a worktree, stop and tell me before making any changes.
