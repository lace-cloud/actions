# Lace CI Credential

A GitHub Action that gives a job a short-lived credential for a team's
Kubernetes cluster through [Lace](https://lace.cloud), with no stored key, and
ends it when the job ends. It is published from the Lace monorepo; changes are
made there, not here.

```yaml
name: deploy
on:
  push:
    branches: [main]
permissions:
  contents: read
  id-token: write          # required: Lace checks the job's GitHub OIDC token
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production  # the GitHub environment the origin names
    steps:
      - uses: actions/checkout@v7
      - uses: lace-cloud/actions/ci-credential@v1
        with:
          organization: acme
          connection: payments-cluster
          identity: deploy
      - name: Deploy
        run: |
          kubectl apply -f deploy/
          kubectl rollout status deployment/payments --namespace payments
```

The action installs the `lace` release Lace pins, after checking its
signature, takes the credential, and writes a kubeconfig whose user asks that
`lace` for each fresh credential. Each credential lasts at most an hour.

## A cluster reached through Lace's connector

Where Lace reaches the cluster through its connector, because its API server
admits only listed addresses or a private network, the action also starts
the relay kubectl reaches the cluster through (`lace ci relay`). The relay
writes its proxy into the kubeconfig, outlives the action's step, and ends
with the job, as below. The step prints where the relay's log is, a file of
its own in the job's temporary directory (`RUNNER_TEMP`), which says why a
kubectl call did not reach the cluster. A relay that cannot start fails the
step with its reason and its log. On a cluster Lace reaches directly,
nothing is started.

The relay ends with its job, at whichever end comes first:

- the action's last step, which ends the job's credentials (`lace ci end`),
  with `lace` v2.84.0 or later; with an earlier `lace`, the relay ends at the
  first kubectl call after that step;
- GitHub's runner ending the job's processes, by `RUNNER_TRACKING_ID`, for
  steps it runs on its own host, unless the runner's process cleanup is off;
- the removal of the job's container, in a container job (`container:`);
- the runner emptying the job's temporary directory, which removes the
  credentials kept there, when the job ends or, where the runner stopped
  first, when its next job starts.

Where none of these comes, the relay asks Lace for nothing on its own, so
its credential ends at its hour. On Windows the relay runs with no console,
so a later step's cancel or timeout does not end it.

## No secret: a trusted CI origin

The action holds no Lace credential. It signs in with the job's own GitHub
Actions ID token, which Lace admits as a job of a trusted CI origin an admin
of the organization registered for the team, for a runtime identity of the
connection that trusts that origin. A job of an origin not yet registered is
refused, and presents itself to the organization `organization` names, for an
admin to register in the organization's settings (Trusted CI origins); then
run the job again. The [Kubernetes guide](https://lace.cloud/docs/kubernetes)
covers origins, runtime identities and what Lace records of each credential.

## Inputs

| Input | Required | Default | |
|---|---|---|---|
| `connection` | yes | | The team's connection to the cluster, by its name or id. |
| `identity` | yes | | The runtime identity of that connection the job acts as. |
| `organization` | no | empty | The Lace organization (its slug) the team belongs to. |
| `team` | no | empty | The team whose connection this is, needed only where two teams the job's origin is registered for each have a connection of that name. |
| `kubeconfig` | no | empty | Where the kubeconfig is written; a relative path is taken from the workspace. Empty: `kubeconfig` in the job's temporary directory (`RUNNER_TEMP`). |
| `api-url` | no | `https://lace.cloud` | The Lace API the credential is asked of. |

An empty input leaves the job's own setting in force, as an unset flag does
for the CLI: an empty `organization` is the job's `LACE_ORGANIZATION`, and an
empty `team` its `LACE_TEAM`.

## The kubeconfig

| Output | |
|---|---|
| `kubeconfig` | The kubeconfig's absolute path. |

The action makes the kubeconfig the job's, so every later step, in any shell,
finds it through two variables:

- `KUBECONFIG`, which kubectl and helm read;
- `KUBE_CONFIG_PATH`, which Terraform's Kubernetes and Helm providers read:
  they do not read `KUBECONFIG`.

Its user runs the installed `lace` by its path, so later steps need no `lace`
on their `PATH`.

## When the job ends

When the job ends, whether it passed, failed or was cancelled, the action's
own last step, `Post` and the step's name, runs `lace ci end`. That ends every
credential Lace issued to the job, whether or not the job kept it: Lace
deletes each credential's Secret, and the cluster refuses its token within
seconds.

Three cases leave a credential to end at its hour:

- a runner that is lost, or a job GitHub terminates five minutes after it was
  cancelled, where that last step never runs;
- Lace not answering that step, which then fails, naming the error;
- a job cancelled while a credential is still being issued at the moment that
  step asks Lace.

## Two uses in one job

A job can use the action more than once, for two clusters for example. The
second use installs nothing: it runs the `lace` the first installed. Only the
first use's last step ends the job's credentials, every use's among them; a
later use's last step says so and ends nothing. GitHub's runner runs the last
steps of a job's actions in the reverse of the order their actions ran
([actions/runner](https://github.com/actions/runner/blob/55f52e57985ab40b2bce0e5747564787525abaae/src/Runner.Worker/ExecutionContext.cs#L335-L369),
a stack), so the first use's runs after the last step of every step that
came after it, and no credential ends while one of those still uses it.

## Runners

The action runs where the `lace` CLI is published:

- **Linux, amd64 and arm64:** GitHub's Linux runners as they come. The action
  installs minisign with `apt-get` when the runner lacks it, using `sudo`
  unless the job already runs as root.
- **macOS on Apple silicon:** with minisign on `PATH` first, for example a
  step that runs `brew install minisign`.
- **Windows, amd64:** with [minisign](https://github.com/jedisct1/minisign) on
  `PATH` first. bash and PowerShell come with GitHub's Windows runners.
- **Intel Macs** are refused: no `lace` is published for them.
- **A self-hosted runner** needs v2.327.0 or later, the first to run `node24`
  actions, with bash and curl.

## A container job

In a container job (`container:`), the action's steps run in the job's
container, as its root user unless the image names another, so what they
make in the job's temporary directory (`RUNNER_TEMP`) is root's. GitHub's
runner empties that directory as its own user, at each job's start and end,
and leaves what that user may not delete
([Variables reference](https://docs.github.com/en/actions/reference/workflows-and-actions/variables)).
So, run as root, the action gives the directory it installs `lace` in,
`lace-bin`, to the owner of `RUNNER_TEMP`, and `lace ci credential` gives it
the directory it keeps the job's credentials in, `lace-ci`, with `lace`
v2.84.0 or later. With an earlier `lace`, `lace-ci` stays root's, and the
next job on that runner that runs on its host fails to take its credential,
unable to open that directory.

## With the CLI

A job that installs `lace` itself, from an image that carries it for example,
signs in and ends its credentials with the CLI. Its last step runs with
`if: always()`, so a failed step or a cancel still ends them:

```yaml
name: deploy
on:
  push:
    branches: [main]
permissions:
  contents: read
  id-token: write          # required: Lace checks the job's GitHub OIDC token
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production  # the GitHub environment the origin names
    steps:
      - uses: actions/checkout@v7
      - name: Install the Lace CLI
        run: |
          sudo apt-get update && sudo apt-get install -y minisign
          curl -fsSL https://releases.lace.cloud/install.sh | sh -s -- --install-dir "$HOME/.local/bin"
          echo "$HOME/.local/bin" >> "$GITHUB_PATH"
      - name: Sign in to the cluster
        shell: bash
        run: |
          lace ci credential --org acme --connection payments-cluster --identity deploy --kubeconfig "$RUNNER_TEMP/kubeconfig"
          lace ci relay --kubeconfig "$RUNNER_TEMP/kubeconfig"
      - name: Deploy
        shell: bash
        run: |
          export KUBECONFIG="$RUNNER_TEMP/kubeconfig"
          kubectl apply -f deploy/
          kubectl rollout status deployment/payments --namespace payments
      - name: End the job's credentials
        if: always()
        shell: bash
        run: lace ci end
```

`lace ci relay`, right after `lace ci credential`, starts the relay on a
cluster Lace reaches through its connector and prints where its log is; on a
cluster Lace reaches directly it writes nothing and exits 0. The
[Kubernetes guide](https://lace.cloud/docs/kubernetes) gives the same steps
with `shell: pwsh`.

## Versions

`v1` moves to the newest `v1.N` release of `lace-cloud/actions`; `v1.N` never
changes. Each `v1.N` installs the `lace` release that was current when it was
published, after verifying the installer's signature under Lace's
release-signing key. Pin `@v1.N` to hold a release still. The commit each
`v1.N` tag points at is titled `actions v1.N: lace vX.Y.Z`, naming the `lace`
release every action of that tag installs. The
[repository's README](https://github.com/lace-cloud/actions#releases) lists
every `v1.N`, newest first, with that release.

## License

[BUSL-1.1](https://github.com/lace-cloud/actions/blob/main/LICENSE), the repository's licence.
