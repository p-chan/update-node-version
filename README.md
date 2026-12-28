# update-node-version

English | [日本語](README.ja.md)

A GitHub Action that updates the Node.js version in `.node-version` to the latest release, with security-release awareness and an optional release cooldown.

- Pins an exact version such as `24.11.1`, so every developer and CI job uses the same Node.js
- Uses new releases right away, or after a cooldown that security releases skip
- Lists the vulnerabilities an update fixes, and warns when the major version reaches end-of-life
- Tells whether the update is major, minor or patch, like Dependabot
- Runs on Linux runners with only `bash`, `curl` and `jq`

## Why

A version such as `24` in `.node-version` resolves differently depending on the version manager and on what is installed or cached. Developers and CI can end up on different patch releases without noticing.

Pinning the full version fixes this, but someone has to keep it up to date. This action does that for you: run it on a schedule and pass its outputs to an action that opens a pull request.

## Usage

```yaml
name: Update Node.js

on:
  schedule:
    - cron: "0 0 * * *"
  workflow_dispatch:

permissions:
  contents: write
  pull-requests: write

jobs:
  update:
    if: github.ref == 'refs/heads/main' # Replace main with your default branch
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        include:
          - update-types: minor, patch
            branch: update-node-version
          - update-types: major
            branch: update-node-version-major
    steps:
      - uses: actions/checkout@v7
      - id: update
        uses: p-chan/update-node-version@v0
        with:
          track: lts
          update-types: ${{ matrix.update-types }}
          pull-request-branch: ${{ matrix.branch }}
      - uses: peter-evans/create-pull-request@v8
        with:
          branch: ${{ matrix.branch }}
          delete-branch: true
          title: ${{ steps.update.outputs.title }}
          commit-message: ${{ steps.update.outputs.title }}
          body: ${{ steps.update.outputs.body }}
          labels: ${{ steps.update.outputs.security == 'true' && 'security' || '' }}
```

The matrix opens one pull request for updates within the current major version, and another for major updates to the newest LTS major version. See [Separate pull requests for major and minor updates](#separate-pull-requests-for-major-and-minor-updates).

The `if` condition skips manual runs on other branches, which would otherwise overwrite or delete the branch of the open pull request. `peter-evans/create-pull-request` runs even when nothing is updated. When the version file no longer differs from the base branch, for example because you upgraded Node.js another way, it closes the pull request by deleting its branch. If you close a pull request without merging, the version it proposed is skipped, like Dependabot does. See [Closed pull requests](#closed-pull-requests).

> [!NOTE]
> To create pull requests with `GITHUB_TOKEN`, enable "Allow GitHub Actions to create and approve pull requests" in the repository or organization settings under Actions > General.
>
> Workflow runs for pull requests created with `GITHUB_TOKEN` need approval before they start. To run your CI on them without approval, pass a GitHub App token or a personal access token to `peter-evans/create-pull-request`.

## Inputs

| Name | Default | Description |
| --- | --- | --- |
| `path` | `.node-version` | Path to the version file. Any file in the same format, such as `.nvmrc`, works. |
| `track` | | Which major version a major update moves to: `lts` or `latest`. Required when `update-types` includes `major`. See [Tracks](#tracks). |
| `update-types` | `major, minor, patch` | The types of update to apply, separated by commas. The newest release of these types is used, and newer releases of other types are skipped. Set `minor, patch` to stay on the current major version. Before 0.5.0, this was `track: major`: to migrate, remove `track` and remove `major` from `update-types`. |
| `cooldown` | `0` | Days after its release date (UTC) before a release is used, from 0 to 9999. Security releases are used without waiting. Before 0.6.0, the default was `3`: to keep it, set `cooldown: 3`. See [Cooldown](#cooldown). |
| `pull-request-branch` | | The branch of the pull request, the same as the one passed to `peter-evans/create-pull-request`. When set, a version whose pull request was closed without merging is skipped. See [Closed pull requests](#closed-pull-requests). |
| `token` | `${{ github.token }}` | The token to read the pull requests on `pull-request-branch`. It needs `pull-requests: read`. |

## Outputs

| Name | Description |
| --- | --- |
| `updated` | Whether the file was updated (`true` or `false`). |
| `current-version` | The version before the update, without a leading `v`. |
| `new-version` | The version after the update, without a leading `v`. The same as `current-version` when not updated. |
| `update-type` | The part of the version that changed (`major`, `minor` or `patch`). Empty when not updated. |
| `security` | Whether the update includes a security release released after the current version, or fixes a known vulnerability (`true` or `false`). When the major version changes, security releases of the new major version released on or before the release date of the current version are not counted. Vulnerabilities they fix that affect the current version are still detected through `cves`. |
| `cves` | A JSON array of the vulnerabilities the update fixes, each with `ids`, `severity`, `description` and `url`. |
| `eol` | Whether the major version of `new-version` has reached end-of-life (`true` or `false`). |
| `eol-date` | The end-of-life date of the major version of `new-version`, such as `2028-04-30`. |
| `title` | A pull request title for the update in the style of Dependabot, such as `chore(deps): bump Node.js from 24.20.0 to 24.22.0`. When `security` is `true`, `[security] ` follows the colon. Empty when not updated. |
| `body` | A pull request body in Markdown, with links to the releases and the fixed vulnerabilities. Empty when not updated. |

## How it works

### Tracks

`track` decides which major version a major update moves to. Without major updates, `track` is not needed.

| Inputs | Updates to | Example from `22.x` when 24 is the newest LTS and 25 is the newest major |
| --- | --- | --- |
| `update-types: minor, patch` | The latest release of the current major version | The latest `22.x` |
| `track: lts` | The latest release of the newest LTS major version | The latest `24.x` |
| `track: latest` | The latest release of the newest major version, including non-LTS ones | The latest `25.x` |

`update-types: minor, patch` never makes breaking changes, so you can merge its pull requests with confidence and upgrade the major version yourself. `lts` and `latest` move to a new major version, which can include breaking changes, so review their pull requests as a major upgrade.

With `track` and `update-types` without `major`, the action stays on the current major version too, and prints a notice when it skips a major update to the major version `track` follows. Without `track`, newer major versions are not checked.

When the current major version is newer than the one `track` follows, such as a non-LTS version with `track: lts`, the action updates within the current major version and never downgrades.

From Node.js 27, every major version becomes LTS about six months after its first stable release. `latest` moves to a new major version after its first stable release, and `lts` moves after it becomes LTS, both subject to the cooldown.

Pre-releases, including alpha releases such as `27.0.0-alpha.0.3.0`, are always ignored, and the version is never downgraded.

### Separate pull requests for major and minor updates

Upgrading to a new major version can take a while to test, and the current major version keeps getting security releases in the meantime. That is why the example in [Usage](#usage) runs the action in two jobs with a matrix: one with `update-types: minor, patch`, and one with `update-types: major`.

Keep them in separate jobs, not in steps of one job, because both update the same file. If the second matrix entry used `update-types: major, minor, patch` instead, it would open a duplicate of the `minor, patch` job's pull request once you are on the major version it follows. With `major` only, the major job skips minor and patch updates, so after you merge the major update, the pull request for it is not reopened. On the next run, the `minor, patch` job replaces the pull request for the previous major version with an update within the new major version on the same branch, or closes it when there is nothing to update.

`track: lts` in the example applies to both jobs, but it only changes what the major job updates. In the `minor, patch` job, it only makes the action print a notice when it skips a major update. To move to non-LTS major versions too, replace `lts` with `latest`.

To get every update in one pull request instead, remove `strategy` and `update-types: ${{ matrix.update-types }}`, and replace `${{ matrix.branch }}` with a branch name such as `update-node-version`.

### Closed pull requests

When `pull-request-branch` is set, closing a pull request without merging skips the version it proposed, like Dependabot does. A newer version is proposed again, in a new pull request, and an older version is not used instead.

- The version is read from a hidden comment that the action adds to the pull request body.
- Pull requests that `peter-evans/create-pull-request` closed by deleting their branch are not counted, and neither are merged pull requests. A pull request counts as closed by `peter-evans/create-pull-request` when the same account deleted its branch within 5 seconds of its closing.
- When major and minor updates share a pull request, closing a pull request for a major update also holds back updates within the current major version until the new major version has a newer release. [Separate pull requests for major and minor updates](#separate-pull-requests-for-major-and-minor-updates), as in [Usage](#usage), avoid this.
- To get a skipped version after all, reopen the pull request. Its branch is deleted on the next run after you close it, because nothing is updated, so restore the branch first.
- If the pull requests cannot be read, the action prints a warning and updates as usual.

### Cooldown

By default, a release is used as soon as it is available. With `cooldown`, a release is used only once that many days have passed since its release date in UTC.

Set `cooldown: 3` if you merge the pull requests automatically. A broken release is sometimes fixed within a few days, such as Node.js 22.5.0, which crashed and was fixed two days later, and the cooldown lets you skip it. It also gives tools that publish Node.js separately, such as the Docker images, time to catch up.

The cooldown can also delay security fixes, because some of them are not marked as security releases. For example, Node.js 26.15.1 fixed [CVE-2026-143945](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability) as a regular release. That is why there is no cooldown by default.

Releases marked as security releases skip the cooldown. When a newer release is a security release, the action updates to the newest release that is either a security release or past the cooldown. For example, with `cooldown: 3`:

| Release | Released | Security release | |
| --- | --- | --- | --- |
| `24.10.0` | 30 days ago | No | Current |
| `24.11.0` | 2 days ago | Yes | Updated to this one |
| `24.11.1` | 1 day ago | No | Updated to in a later run |

### End-of-life

When the major version has reached end-of-life, the action still updates to its latest release, and it also prints a warning and sets the `eol` output. The pull request body includes the warning too.

### File format

The file must contain a full version, `major.minor.patch` without leading zeros, optionally prefixed with `v`. The action keeps the leading `v`, surrounding whitespace and line endings as they are.

Versions such as `24`, `24.11` and `lts/*` make the action fail, with a suggestion for a full version. They resolve to different releases on different machines, which this action aims to prevent.

### Data sources

| Data | Source |
| --- | --- |
| Releases and security releases | [Node.js release index](https://nodejs.org/dist/index.json) |
| End-of-life dates | [Node.js release schedule](https://github.com/nodejs/Release/blob/main/schedule.json) |
| Vulnerabilities | [Node.js Security Working Group](https://github.com/nodejs/security-wg/blob/main/vuln/core/index.json) |
| Closed pull requests | GitHub REST API, only with `pull-request-branch` |

The release index is required. If the other sources are unavailable, the action prints a warning and continues without them.

## Requirements

A Linux runner with `bash`, `curl` and `jq`. They are preinstalled on GitHub-hosted Linux runners. On self-hosted runners, install them first. Other runners are not supported, and the action fails on them.

## License

[MIT](LICENSE)
