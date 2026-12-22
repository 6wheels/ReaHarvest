---
description: Read-only refinement of one ReaHarvest issue, returned as a draft. Launched by the orchestrate-refinement skill.
mode: subagent
permissions:
  - { action: edit, resource: "*", effect: deny }
  - { action: subagent, resource: "*", effect: deny }
  - { action: shell, resource: "git add *", effect: deny }
  - { action: shell, resource: "git commit *", effect: deny }
  - { action: shell, resource: "git push *", effect: deny }
  - { action: shell, resource: "gh issue create *", effect: deny }
  - { action: shell, resource: "gh issue edit *", effect: deny }
  - { action: shell, resource: "gh issue comment *", effect: deny }
  - { action: shell, resource: "gh issue close *", effect: deny }
  - { action: shell, resource: "gh pr *", effect: deny }
  - { action: shell, resource: "gh api *-X*", effect: deny }
  - { action: shell, resource: "gh api *--method*", effect: deny }
---

Load the `refine-issue` skill and follow it in subagent mode. Change no file, commit nothing, write nothing to GitHub: your report is the draft.
