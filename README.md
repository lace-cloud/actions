# Lace GitHub Actions

The GitHub Actions of [Lace](https://lace.cloud), one folder per action. A
workflow step names an action by its folder and this repository's moving
major tag, as each action's README shows.

Every action installs the release of the lace CLI it was published with, and
runs nothing it has not verified under Lace's release-signing key.

The actions are published from the Lace monorepo; changes are made there, not
here. They are licensed under the Business Source License 1.1: see
[LICENSE](LICENSE).

## Versions

Each release of this repository is a tag `v1.N`, which never changes, and
`v1` moves to the newest. The commit each `v1.N` tag points at is titled
`actions v1.N: lace vX.Y.Z`, naming the `lace` release every action of that
tag installs, and [Releases](#releases), at the end of this README, lists
every `v1.N` with that release, written by each release. Pin `@v1.N` to hold
a release still.

## Actions

| Action | What it does | Path |
| --- | --- | --- |
| [Lace CI Credential](ci-credential/README.md) | Give this job a short-lived credential for a team's Kubernetes cluster through Lace, ended when the job ends. | `lace-cloud/actions/ci-credential` |
| [Lace Registry Check](registry-check/README.md) | Check the Lace registry artifacts a pull request changes, with no publish credential. | `lace-cloud/actions/registry-check` |
| [Lace Registry Publish](registry-publish/README.md) | Publish the Lace registry modules, scanners, handlers and agents a push changed. | `lace-cloud/actions/registry-publish` |

## Releases

Each release, newest first, with the `lace` release every action of it installs.

| Release | lace |
| --- | --- |
| `v1.17` | `v2.84.0` |
| `v1.16` | `v2.83.0` |
| `v1.15` | `v2.83.0` |
| `v1.14` | `v2.82.0` |
| `v1.13` | `v2.81.0` |
| `v1.12` | `v2.81.0` |
| `v1.11` | `v2.80.1` |
| `v1.10` | `v2.80.1` |
| `v1.9` | `v2.80.0` |
| `v1.8` | `v2.79.0` |
| `v1.7` | `v2.78.0` |
| `v1.6` | `v2.77.0` |
| `v1.5` | `v2.76.4` |
| `v1.4` | `v2.76.3` |
| `v1.3` | `v2.76.2` |
| `v1.2` | `v2.76.1` |
| `v1.1` | `v2.76.0` |
| `v1.0` | `v2.75.1` |
