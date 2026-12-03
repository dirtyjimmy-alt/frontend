# Upstream synchronization

`main` tracks `remnawave/frontend:main` by fast-forward. Develop fork-specific features on branches cut from `downstream` and open pull requests against `downstream`. While `main` is the default branch, an external hourly schedule dispatches **Sync upstream main** on `downstream`. If `downstream` becomes the default, the workflow's own GitHub Actions schedule takes over.

The workflow runs at minute 17 of each hour (UTC) and supports **Run workflow** on `downstream`. Dagger fetches only the two fork heads and upstream `main` using `--no-tags`. It prepares any required Git objects and candidate refs in an isolated container. A separate runner step pushes only `main` and `downstream` with fast-forward checks. A clean merge preserves downstream commits. An unchanged run creates no commits. Tags, releases and other branches are outside the sync.

On a merge conflict, the run advances the mirror when possible, prints the conflicting paths and exits with an error. Resolve the merge of the fork's `main` into `downstream` using a normal development branch and pull request. Rerun the workflow after merging the resolution. A concurrent remote change or a rewritten upstream history cannot force-update either branch.

The normal credential is the repository's built-in `GITHUB_TOKEN` with contents write permission. If GitHub rejects an upstream change to workflow files, configure a token scoped to this fork with Contents and Workflows write access in the Actions secret `FORK_SYNC_TOKEN`. Only the publishing step receives the token.

Run the regression checks against disposable local repositories with `sh ci/fork-sync/test.sh`.
