---
description: Plans and implements one ready ReaHarvest issue in its own worktree. Launched by the orchestrate-implementation skill, on the model advised in progress/M<n>.md.
mode: subagent
permissions:
  - { action: shell, resource: "git push *", effect: deny }
  - { action: shell, resource: "git -C * push *", effect: deny }
  - { action: shell, resource: "gh pr *", effect: deny }
---

Load the `implement-issue` skill and follow it in subagent mode, for the steps your prompt names.
