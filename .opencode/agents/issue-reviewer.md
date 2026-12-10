---
description: Read-only code review of the branch of one ReaHarvest issue, launched by the orchestrate skill on the model the user confirmed.
mode: subagent
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: subagent
    resource: "*"
    effect: deny
---

Load the `orchestrate` skill and follow its step 6 (Review), as the reviewer. Change no file, commit nothing, write nothing to GitHub.
