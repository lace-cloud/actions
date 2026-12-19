# Lace Registry Check

A GitHub Action that checks the [Lace](https://lace.cloud) registry artifacts a
pull request changes, without a publish credential. It is published from the Lace
monorepo; changes are made there, not here.

Add `.github/workflows/check.yml` to the repository that holds your
artifacts:

```yaml
# .github/workflows/check.yml
name: check
on:
  pull_request:
    branches: [main]
permissions:
  contents: read
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: lace-cloud/actions/registry-check@v1
```

Pair it with
[`lace-cloud/actions/registry-publish`](https://github.com/lace-cloud/actions/tree/main/registry-publish)
on pushes to `main`.

## What it checks

For each artifact directory the pull request changes, the action requires:

- for a module, that `lace module validate` passes and the certification it
  records is `already-lace-style`, resolving each `lace.cloud/` child as the module's
  audience does (below). A module whose child its audience cannot see fails,
  naming the child. It runs first, so the certification the version's
  standing reads is the one it just wrote;
- that the manifest and its README pass `lace registry validate`, the
  validation the registry's publish runs on the same bytes: the envelope, the
  axis and its runtime shape, the identity fields, and every axis-specific
  rule. A refusal carries the publish's own message in the log and an error
  annotation on the manifest;
- that its version stands where a publish of this content succeeds. The check
  asks the registry, with `lace registry validate --standing`, where the
  version stands, by the comparison the publish makes with the release
  already at that version. It passes a version the registry neither holds nor
  has withdrawn, and one it holds with this same content: the same manifest
  bytes and, for a module, the same tree, Bundle and lockfile, under the same
  visibility, which a publish answers `unchanged`, so a pull request that
  repeats a published release passes. It refuses a version the registry holds
  with other content (a version published before and edited since, a version
  a branch reverted to, whatever the base branch declares) or under the other
  visibility, and one it has withdrawn, which was published once, whose
  release is no longer in the Registry, and which cannot be published again.
  A module's content is what its publish sends beside the manifest: the tree
  its certification certifies, its `.lace/bundle.pb` and its
  `.terraform.lock.hcl`. A module whose validation failed is still checked by
  the validator, without its standing, since its tree has no certification to
  send. The identity and the version are the ones `lace registry validate`
  read from the manifest, the publish's own reading of its YAML in any style
  it accepts. A module's identity is its `author`, `name` and `bundle.system`,
  its address `lace.cloud/<author>/<name>/<system>`, and each system has its
  own versions; every other axis's identity is its `<axis>/<author>/<name>`.

What depends on who publishes is decided only by the publish: whether the
token may act as the manifest's `author`, whether an `in-tree` runtime may
publish to the public catalog, and a module's archive and certification.

The check validates against the Lace API named by `api-url`, which runs the
validator of the Lace release deployed there. A field that is merged in Lace
but not yet deployed to that API is refused by the check.

Every changed manifest is checked. A failure is recorded, the action goes on to
the next manifest, and the step fails at the end naming each failed one. The
job summary holds a table of every manifest, its axis and its result.

## Visibility and the token

Set `visibility` to the visibility the manifests publish with.

`visibility: public` (the default) needs no credential. The Registry answers
anyone for its public releases, so the check asks with none: `lace registry
validate --standing` for where the version stands among them, and `lace module validate --view public`,
which resolves each `lace.cloud/` child as a public module's publish does. A
public module's children must be public, so a public module that calls an
org-private child fails the check, naming the child. Fork pull requests, which
receive no repository secrets, are checked the same way.

`visibility: org_private` reads your organization's private releases, so it
needs an org service token carrying `registry:read`: the `token` input, or
the job's `LACE_TOKEN` when the input is empty. Without either the check fails
before it checks anything, naming the input. With one, the check asks the
registry and validates each module as that organization.

```yaml
      - uses: lace-cloud/actions/registry-check@v1
        with:
          token: ${{ secrets.LACE_READ_TOKEN }}
          visibility: org_private
```

The `token` is read-only: no service token can publish, since a publish is
the publishing job's own ID token. The action runs on `pull_request`, where
the pull request's Terraform runs; the CLI keeps every Lace credential out of
Terraform's environment.

A public check cannot see an org-private artifact. An artifact's identity
(module, scanner, handler or agent) names no visibility, so one your
organization already published privately at the same identity and version
passes a public check and is refused at publish: `409 conflict`,
or `409 visibility_mismatch` when the content is byte-identical. Publish it
under a new version.

An org-private check validates each manifest with the read token's bound
organization before reading where its version stands. Its author must match that
organization's slug; otherwise the check reports the publish's `scope_missing`
refusal and the author remedy. A locally selected organization cannot change
this check. An in-tree runtime cannot publish privately.

## Inputs

| Input | Default | |
|---|---|---|
| `token` | none | A service token of the publishing organization carrying `registry:read`. Required for `visibility: org_private` unless the job sets `LACE_TOKEN`. Empty: the job's `LACE_TOKEN`. A public check sends none, whatever the job sets. |
| `visibility` | `public` | `public` or `org_private`: the registry visibility the manifests publish with. |
| `api-url` | `https://lace.cloud` | The Lace API whose registry and validator check each manifest, and the one the token belongs to: the Lace the manifests publish to, so `same` means that Lace already holds this content. |

## Requirements

- The action runs on `pull_request` and refuses every other event.
- It finds the changed directories between the pull request's base commit and
  `GITHUB_SHA`, GitHub's merge of the pull request into its base
  ([`pull_request`](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request)),
  the commit the default checkout checks out, and checks their files as
  checked out. Keep `actions/checkout`'s default ref: the action fetches the
  base commit itself and nothing else, so a checkout of another commit, the
  pull request's head among them, checks files that are not the ones it
  compared, and fails when the clone does not hold `GITHUB_SHA`.
- It fetches the pull request's base commit itself, so the default shallow
  checkout is enough; leave `persist-credentials` at its default so it can.
  When it cannot fetch the base it fails, naming the cause.
- The Lace API at `api-url` reachable from the runner. The action installs the
  `lace` release it pins.
- `curl` and `jq` on the runner. `ubuntu-latest` has both; a `container:` job
  needs them in the image. The action installs `minisign` with `apt-get` when
  the runner lacks it, using `sudo` unless the job already runs as root.

## Versions

`v1` moves to the newest `v1.N` release of `lace-cloud/actions`, one version
every action in it shares; `v1.N` never changes. Each `v1.N` installs the
`lace` release that was current when it was published, after verifying the
installer's signature under Lace's release-signing key. Pin `@v1.N` to hold a
release still. The commit each `v1.N` tag points at is titled
`actions v1.N: lace vX.Y.Z`, naming the `lace` release every action of that
tag installs. The [repository's README](https://github.com/lace-cloud/actions#releases)
lists every `v1.N`, newest first, with that release.

## License

[BUSL-1.1](https://github.com/lace-cloud/actions/blob/main/LICENSE)
