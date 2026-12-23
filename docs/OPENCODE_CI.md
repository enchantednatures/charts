# OpenCode AI Workflows

This repository runs the OpenCode CLI on the `charts-runner` ARC scale set inside
the cluster. The workflow supports manual reviews, feature/fix PRs, automatic PR
review, and `/oc` comments.

## Prerequisites

- The `charts-runner` ARC scale set is deployed from
  `enchantednatures/HomeCluster` (`kubernetes/apps/actions-runner-system/runners/app/charts-runner.yaml`).
- Repository secrets:
  - `OPENCODE_API_KEY` — OpenCode Go key for `deepseek-v4.1-flash`.
  - `OPENCODE_GITHUB_TOKEN` — fine-grained PAT with Contents, Pull requests, and
    Issues read/write for this repository. The PAT triggers normal CI on PRs
    created by the agent.
- Until both secrets are set, the jobs no-op with a notice rather than failing.

## Triggers

- **Actions → OpenCode → Run workflow**: `review-pr`, `implement-feature`, or
  `fix-issue` with a PR number, issue number, or feature description.
- **Automatic review** on same-repo PRs (`opened`, `synchronize`, `reopened`,
  `ready_for_review`). Drafts, forks, `opencode/*` branches, and PRs labeled
  `no-ai-review` are skipped. Set `OPENCODE_AUTO_REVIEW=false` to disable it.
- **Comments**: `/oc` or `/opencode` on a PR, review thread, or issue. Only
  owners, members, and collaborators can trigger write runs; write comments are
  limited to same-repo PRs.

## Templates

- `review-pr` — read-only chart review; posts one `gh pr review` comment.
- `implement-feature` — creates a branch, implements the chart change, validates,
  pushes, and opens a draft PR.
- `fix-issue` — reads an issue, fixes it, validates, and opens a draft PR with
  `Closes #N`.

The commands live in `.opencode/commands/`; the reviewer agent is
`.opencode/agents/reviewer.md`. `scripts/opencode-command.sh` expands
`$ARGUMENTS` because `opencode run` does not expand slash commands.

## Validation performed by the agent

The write jobs install Helm 3.17, helm-unittest v0.8.2, and the Python CI
requirements before running OpenCode. The templates ask the agent to run:

- `make lint`
- `make test` / `make test-app` when chart behavior changes
- `make test-schema` when values or the schema change
- `make test-kube-version`
- `make check-docs`, `make check-markdown-links`, `make check-changelog`
- `hack/check-version-bump.sh` when available
- `git diff --check`

## Chart rules

- Bump a packaging-relevant chart version in `Chart.yaml`; run
  `make update-locks` after a library version bump.
- Never commit packaged `.tgz` files.
- Update the generated values reference with `make docs` only when Docker is
  available; otherwise note it in the PR.

## Secrets and safety

- Review jobs use `GITHUB_TOKEN` with read-only contents; they can comment but
  cannot push. Write jobs use `OPENCODE_GITHUB_TOKEN`.
- Commits made by write jobs (manual dispatch or `/oc` comments) use the
  requester's GitHub identity: their public profile email when set, otherwise
  their GitHub noreply address. `OPENCODE_GIT_NAME` and `OPENCODE_GIT_EMAIL`
  override both when set explicitly.
- The AI opens draft PRs. Branch protection on `main` is the hard guard.
- `OPENCODE_API_KEY` is available to the agent process; keep write triggers
  maintainer-only and use a scoped PAT.

## Local use

```text
/review-pr 236
/implement-feature add a values schema test for the new probe
/fix-issue 42
```

Preview the CI prompt:

```bash
bash scripts/opencode-command.sh --print review-pr 236
```

## Troubleshooting

| Symptom | Check |
|---|---|
| Job queued forever | `charts-runner` ScaleSet exists and its listener is registered: `kubectl get autoscalingrunnersets -n actions-runner-system`. |
| No-op notice | Set `OPENCODE_API_KEY` and `OPENCODE_GITHUB_TOKEN`. |
| `helm: command not found` | The write job installs Helm via `azure/setup-helm`. |
| `helm unittest` missing | The write job installs helm-unittest v0.8.2; check the chart tooling step. |
| PR not created | Check the PAT scopes and the `opencode` log for the failed validation. |
