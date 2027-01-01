---
name: split
description: Split one out-of-scope task out of the current session into a handoff brief that a new session takes over.
disable-model-invocation: true
---

The user wants to move one task out of this session so that a different agent session owns it. The user's text after `/split` names the task. If it is empty or vague, pick the most recent out-of-scope finding or offer, and name it in your reply.

You are the parent session. Do not start the task yourself.

1. Generate a random UUID for the new session, for example with `python3 -c "import uuid; print(uuid.uuid4())"`.

2. Write a brief to `<your session folder>/files/split-<short-kebab-name>.md`. Use this structure:

   ```md
   # Split: <title>

   Parent session: <your session ID>
   Child session: <the new session UUID>

   ## Your only job

   <One or two short paragraphs: what the task is, why it matters, and what "done" means, for example "PR open, checks green, Copilot Code Review addressed". The new session's first prompt shows this section, so the user can see the task at a glance.>

   ## Where

   - Repository: <repo name and local path>
   - Worktree: <create `~/repositories/<repo>-worktrees/<short-description>` from the latest default branch, unless an existing one is named here>
   - Work item: <AB#id, or "none yet">

   ## What the parent already knows

   <Facts, file paths with line numbers, commands, run IDs, PR URLs, and decisions that the user already made. Include only what this task needs.>

   ## Out of scope

   <The parent's task and every other finding from the parent session. The new session must not work on these. If it finds more unrelated issues, it lists them in its final message and does not fix them.>
   ```

   The brief must be self-contained. The new session cannot see this conversation. Do not put PHI, PII, secrets, or tokens in the brief.

3. Remove the task from your own plan and todos. From now on, treat it as out of scope for this session.

4. Start the new session. Run this from the directory where the new session should start:

   ```text
   ~/.copilot/skills/split/split.sh <the new session UUID> <short-kebab-name> <your session ID> <absolute path of the brief>
   ```

   The short kebab name becomes the session name and the tab title, so keep it to one to three words, for example `fix-opencode` or `renovate`.

   In Windows Terminal on WSL, it opens a new tab that runs `copilot`. Otherwise, it prints a command. Reply with the status line. If the script printed a command, put that command in a code block so that the user can paste it into a new terminal.

5. Then continue the parent's original task, if any work on it is left.
