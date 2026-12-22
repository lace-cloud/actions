# Lace Registry Publish

A GitHub Action that publishes the [Lace](https://lace.cloud) registry modules,
scanners, handlers and agents a push changed. It is published from the Lace
monorepo; changes are made there, not here.

Add `.github/workflows/publish.yml` to the repository that holds your
artifacts:

```yaml
# .github/workflows/publish.yml
name: publish
on:
  push:
    branches: [main]
permissions:
  contents: read
  id-token: write
jobs:
  publish:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: lace-cloud/actions/registry-publish@v2
        with:
          organization: acme
```

Pair it with
[`lace-cloud/actions/registry-check`](https://github.com/lace-cloud/actions/tree/main/registry-check)
on pull requests.

## No secret: a trusted CI origin

The action holds no Lace credential. Each publish, and the validation of a
module before it, carries the job's own GitHub Actions ID token, and Lace
admits it once your organization registered the job as a trusted CI origin:
this repository (by its GitHub id, so a rename keeps publishing), the branch
`publish.yml` runs on, the workflow, and the GitHub environment when you name
one. A publish from any other repository, branch, workflow or environment, or
from a pull request, is refused.

The first run presents itself: it is refused, and the job presents its ID
token to the organization `organization` names, which records that whoever
runs it controls the repository and grants nothing. A run on another branch,
workflow or environment presents its own origin the same way. An admin of that
organization then registers the origin in its settings (Trusted CI origins),
choosing who sees what it publishes in the Registry, and you run the job again
to publish; later runs publish with no further step. The admin can change that
for a registered origin there too, without removing it:

| Grant | What it publishes |
|---|---|
| Private (`registry:publish:org`) | private releases, which only your organization's members see |
| Public (`registry:publish`) | public releases, under your organization's own slug (each manifest's `author` is that slug) |

One repository is registered by one organization. Any organization publishes
from its own repository with these same two files.

## What it does

For each file the push changed, the action walks up to the nearest
`manifest.yaml` and publishes that directory with `lace registry register`. A
module is validated first and registered with its tree; the other axes are
registered by their manifest. A module is validated as its publication: the
registry view its children resolve against is the one the publish checks, so a
public module's children must be public, and validate refuses, naming the
child, before anything is published. A `README.md` beside the manifest is published
with it. Publishing unchanged content reports `unchanged`, so a re-run is safe.

Every changed manifest is tried. A refusal is recorded, the action goes on to
the next manifest, and the step fails at the end naming each refused one. The
job summary holds a table of every manifest, its axis and its result.

A push that creates a branch publishes every manifest in the repository.

## Inputs

| Input | Default | |
|---|---|---|
| `organization` | empty | The organization the artifacts are published under, which a first run presents the job to. Empty: the job's `LACE_ORGANIZATION`. |
| `api-url` | `https://lace.cloud` | The Lace API to publish to. |
| `path` | empty | One manifest directory to publish instead of the changed ones. |
| `visibility` | empty | The visibility every release the run publishes means: `public`, which every organization sees, or `org_private`, which only your organization's members see. A publish naming one its origin's grant does not give is refused (`visibility_not_granted`) and publishes nothing, so the workflow holds your releases to what the repository means whatever grant an admin gives its origin. Empty: the grant decides. |
| `skip` | empty | The manifest directories another publisher publishes, which this run leaves alone (below). Empty: every changed directory publishes. |

### Directories another publisher publishes

A repository can hold directories this workflow does not publish because
something else does. `skip` names them: patterns separated by whitespace, each
naming the directories of as many `/`-separated segments as it has from the
repository's root, each segment matched as a shell pattern (`*` any
characters, `?` one, `[...]` one of a set), so `*` never crosses a `/`.
`modules/*/lace/*` names `modules/aws/lace/deployment-role` and not
`modules/aws/s3/bucket`. A changed directory a pattern names is left out, its
row in the job summary naming the pattern, and a `path` one names is refused,
so a hand republish cannot publish it either.

```yaml
      - uses: lace-cloud/actions/registry-publish@v2
        with:
          organization: acme
          skip: >-
            scanners/acme/*
            modules/*/acme/*
```

To republish one directory by hand, give the workflow a `workflow_dispatch`
trigger and pass the directory as `path`. On a push `inputs.path` is empty, so
the action publishes the directories the push changed:

```yaml
# .github/workflows/publish.yml
name: publish
on:
  push:
    branches: [main]
  workflow_dispatch:
    inputs:
      path:
        description: The manifest directory to publish
        required: true
permissions:
  contents: read
  id-token: write
jobs:
  publish:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: lace-cloud/actions/registry-publish@v2
        with:
          organization: acme
          path: ${{ inputs.path }}
```

## Requirements

- The action runs on `push` or `workflow_dispatch` and refuses every other
  event. A `pull_request` run cannot publish by design.
- `id-token: write`: every publish, on every axis, is the job's own GitHub
  OIDC token, its one credential. A run of the `workflow_dispatch` above runs
  on the branch it is dispatched from, which must be the origin's branch.
- The checkout is the commit that triggered the run. The action refuses a
  checkout with `ref:` set to another commit, because the tree it would
  publish is not the tree the run's identity names. It fetches the commit the
  push started from itself, so the default shallow checkout is enough; leave
  `persist-credentials` at its default so it can.
- No `concurrency:` group. Each push publishes the directories between its own
  `before` and `after` commits, so overlapping runs publish disjoint sets and
  registering is idempotent; a group would cancel or queue a run whose
  directories no later run covers.
- `curl` on the runner. `ubuntu-latest` has it; a `container:` job needs it in
  the image. The action installs `minisign` with `apt-get` when
  the runner lacks it, using `sudo` unless the job already runs as root.

## Versions

`v2` moves to the newest `v2.N` release of `lace-cloud/actions`, one version
every action in it shares; `v2.N` never changes. Each `v2.N` installs the
`lace` release that was current when it was published, after verifying the
installer's signature under Lace's release-signing key. Pin `@v2.N` to hold a
release still. The commit each `v2.N` tag points at is titled
`actions v2.N: lace vX.Y.Z`, naming the `lace` release every action of that
tag installs. The [repository's README](https://github.com/lace-cloud/actions#releases)
lists every `v2.N`, newest first, with that release.

## License

[BUSL-1.1](https://github.com/lace-cloud/actions/blob/main/LICENSE)
