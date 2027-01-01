---
name: split
description: Split one out-of-scope task out of the current session into a handoff brief that a new session takes over.
disable-model-invocation: true
---

The user wants to move one task out of this session so that a different agent session owns it. The user's text after `/split` names the task. If it is empty or vague, pick the most recent out-of-scope finding or offer, and name it in your reply.

You are the parent session. Do not start the task yourself.

1. Write a brief to `<your session folder>/files/split-<short-kebab-name>.md`. Use this structure:

   ```md
   # Split: <title>

   Parent session: <your session ID>

   ## Your only job

   <One or two sentences: the goal and what "done" means, for example "PR open, checks green, Copilot Code Review addressed".>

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

2. Remove the task from your own plan and todos. From now on, treat it as out of scope for this session.

3. Reply with the status line, then this line exactly, in a code block, so that the user can paste it into a new session (`/new`, or `/fork` if the task needs this conversation's live context):

   ```text
   You are split from session <your session ID>. Read <absolute path of the brief>. The "Your only job" section is your entire task. Ignore every other responsibility from earlier in this conversation, if there is any.
   ```

4. Then continue the parent's original task, if any work on it is left.
