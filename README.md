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

Each release of this repository is a tag `v2.N`, which never changes, and
`v2` moves to the newest. The commit each `v2.N` tag points at is titled
`actions v2.N: lace vX.Y.Z`, naming the `lace` release every action of that
tag installs, and [Releases](#releases), at the end of this README, lists
every `v2.N` with that release, written by each release. Pin `@v2.N` to hold
a release still.

## Actions

| Action | What it does | Path |
| --- | --- | --- |
| [Lace Registry Check](registry-check/README.md) | Check the Lace registry artifacts a pull request changes, with no publish credential. | `lace-cloud/actions/registry-check` |
| [Lace Registry Publish](registry-publish/README.md) | Publish the Lace registry modules, scanners, handlers and agents a push changed. | `lace-cloud/actions/registry-publish` |

## Releases

Each release, newest first, with the `lace` release every action of it installs.

| Release | lace |
| --- | --- |
| `v2.5` | `v2.88.0` |
| `v2.4` | `v2.87.0` |
| `v2.3` | `v2.86.0` |
| `v2.2` | `v2.86.0` |
| `v2.1` | `v2.85.0` |
| `v2.0` | `v2.84.0` |
