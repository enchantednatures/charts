---
description: Review a ksvc charts pull request without changing it
agent: reviewer
---

Review pull request #$ARGUMENTS.

Read the PR title, description, and diff with `gh pr view $ARGUMENTS` and
`gh pr diff $ARGUMENTS`. Read the working tree for surrounding context (it may
be the base branch or the PR branch, depending on the trigger). Follow
`CONTRIBUTING.md`.

Focus on:

- Helm correctness: template rendering, values schema, required values, and
  upgrade/backward-compatibility behavior
- `Chart.yaml` version bumps and `Chart.lock` updates for library changes
- Tests: helm-unittest coverage for behavior changes, schema positive/negative
  cases, and example rendering
- Generated docs (`make docs`) and README/requirements drift
- No packaged `.tgz` files committed
- Kubernetes version floors (`kubeVersion >= 1.28`) and CRD assumptions

Rules:

- Do not edit files, commit, push, merge, close, or approve anything.
- Post one comment review with
  `gh pr review $ARGUMENTS --comment --body-file -` and a here-document. Do not
  create temporary files.
- Put the marker `<!-- opencode-review -->` at the end of the review body.
- Lead with a one-line verdict, then findings ordered by severity with
  `file:line` references. If there is nothing substantive, say so in one line.
