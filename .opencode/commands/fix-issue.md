---
description: Fix a charts issue and open a draft pull request
agent: build
---

Fix issue #$ARGUMENTS.

1. Read the issue and its comments with
   `gh issue view $ARGUMENTS --comments`.
2. Read `CONTRIBUTING.md` and the affected chart's README.
3. Determine the default branch with
   `gh repo view --json defaultBranchRef -q .defaultBranchRef.name` and create
   `opencode/fix-$ARGUMENTS-<short-kebab-slug>` from `origin/<default-branch>`.
4. Implement a focused fix. Add or update helm-unittest coverage for the
   behavior, and bump the chart version according to the versioning policy.
   Never commit packaged `.tgz` files.
5. Validate with the repository tools:
   - `make lint`
   - `make test` and `make test-app`
   - `make test-schema` when values or the schema change
   - `make test-kube-version`
   - `make check-docs`, `make check-markdown-links`, `make check-changelog`
   - `hack/check-version-bump.sh` when available
   - `git diff --check`
6. Commit with `fix: ...` and open a draft pull request whose body includes
   `Closes #$ARGUMENTS`, a summary, validation, and risks.
7. Never push to the default branch, force-push, merge, or close anything. If
   the issue is not actionable, comment on it with your findings instead of
   opening a PR.
