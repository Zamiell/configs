---
name: vscode
description: Open a requested file (optionally at a line) in the user's currently open VS Code window. Use when the user asks to open, show, or jump to a file in VS Code.
---

Open the requested file in the user's VS Code window that is already open. VS Code runs on Windows and connects to WSL, so the plain `code` command on PATH may open a new window. Use the helper script instead. It finds the live VS Code IPC socket and opens the file in that window.

1. Resolve the file the user asked for to a path. If the request is vague (for example, a file name or a symbol), search the current working directory with glob or grep. If more than one file matches, pick the most likely one and name the others in your reply. If a line is relevant (for example, a function definition), find its line number.
2. Run the script with one or more `path[:line[:column]]` arguments:

   ```text
   ~/.copilot/skills/vscode/open-in-vscode.sh <path>[:line[:column]] [...]
   ```

3. Reply with one line that names the file that you opened. If the script fails, report its error message. If it prints a warning that it could not bring the window to the front, include the warning.
