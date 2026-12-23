---
description: Read-only refinement of one ReaHarvest issue, returned as a draft. Launched by the orchestrate-refinement skill.
mode: subagent
permissions:
  - { action: edit, resource: "*", effect: deny }
  - { action: subagent, resource: "*", effect: deny }
  - { action: shell, resource: "git add *", effect: deny }
  - { action: shell, resource: "git commit *", effect: deny }
  - { action: shell, resource: "git push *", effect: deny }
  - { action: shell, resource: "git -C * add *", effect: deny }
  - { action: shell, resource: "git -C * commit *", effect: deny }
  - { action: shell, resource: "git -C * push *", effect: deny }
  - { action: shell, resource: "gh *", effect: deny }
  - { action: shell, resource: "gh issue view *", effect: allow }
  - { action: shell, resource: "gh issue list *", effect: allow }
  - { action: shell, resource: "gh run view *", effect: allow }
  - { action: shell, resource: "gh run list *", effect: allow }
  - { action: shell, resource: "gh api *", effect: allow }
  - { action: shell, resource: "gh api* -X*", effect: deny }
  - { action: shell, resource: "gh api* --method*", effect: deny }
  - { action: shell, resource: "gh api* -f*", effect: deny }
  - { action: shell, resource: "gh api* -F*", effect: deny }
  - { action: shell, resource: "gh api* --field*", effect: deny }
  - { action: shell, resource: "gh api* --raw-field*", effect: deny }
  - { action: shell, resource: "gh api* --input*", effect: deny }
---

Load the `refine-issue` skill and follow it in subagent mode. Change no file, commit nothing, write nothing to GitHub: your report is the draft.
