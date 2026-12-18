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
tag installs. Pin `@v1.N` to hold a release still.

## Actions

| Action | What it does | Path |
| --- | --- | --- |
| [Lace CI Credential](ci-credential/README.md) | Give this job a short-lived credential for a team's Kubernetes cluster through Lace, ended when the job ends. | `lace-cloud/actions/ci-credential` |
| [Lace Registry Check](registry-check/README.md) | Check the Lace registry artifacts a pull request changes, with no publish credential. | `lace-cloud/actions/registry-check` |
| [Lace Registry Publish](registry-publish/README.md) | Publish the Lace registry modules, scanners, handlers and agents a push changed. | `lace-cloud/actions/registry-publish` |
