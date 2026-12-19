#!/usr/bin/env bash
# The ci-credential action's main step, which main.mjs runs with bash on
# every runner: installs the lace release this copy of the action pins, takes
# a CI credential for the team's connection with `lace ci credential`, starts
# the relay with `lace ci relay` where Lace reaches the cluster through its
# connector, and makes the kubeconfig the job's.
#
# No Lace credential: `lace ci credential` carries the job's own GitHub
# Actions ID token, which Lace admits as a job of a trusted CI origin
# registered for the team, for a runtime identity that trusts that origin.
# The kubeconfig's exec entry runs the installed lace by its path with the
# organization, team, API and timeout this call used, so kubectl, helm and
# Terraform's providers in later steps get fresh credentials with no lace on
# their PATH; nothing is added to GITHUB_PATH.
#
# Inputs, from the runner (run.mjs adds INPUT_API_URL for INPUT_API-URL):
#   INPUT_CONNECTION    the team's connection to the cluster, by its name or id
#   INPUT_IDENTITY      the runtime identity of that connection the job acts as
#   INPUT_ORGANIZATION  the organization, or empty for the job's LACE_ORGANIZATION
#   INPUT_TEAM          the team, or empty for the job's LACE_TEAM
#   INPUT_KUBECONFIG    the kubeconfig's absolute path, in the host's form (main.mjs)
#   INPUT_API_URL       the Lace API the credential is asked of
#   CI_CREDENTIAL_RELAY_LOG
#                       where a relay this step starts writes its log: a file
#                       of this use's own in the job's temporary directory, in
#                       the host's form (main.mjs)
#
# The directory of the installed lace goes to GITHUB_STATE before the
# credential is asked for: the runner keeps a step's state whether or not
# the step fails, and the post step (end.sh) ends every credential Lace
# issued to the job through that lace.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

fail() {
  echo "::error::ci-credential: $*" >&2
  exit 1
}

# GitHub does not enforce `required: true`, so an empty input is refused
# here, before anything is downloaded.
[ -n "${INPUT_CONNECTION:-}" ] || fail "set the connection input: the team's connection to the cluster, by its name or id."
[ -n "${INPUT_IDENTITY:-}" ] || fail "set the identity input: the runtime identity of that connection the job acts as."

# shellcheck source=SCRIPTDIR/../../lib/install-lace.sh
source "${HERE}/lib/install-lace.sh"
install_lace

echo "lace_bin=$(dirname "$(command -v lace)")" >> "$GITHUB_STATE"

# An empty input leaves the job's own setting in force, as an unset flag
# does for the CLI.
export LACE_AUTH_URL="$INPUT_API_URL"
[ -z "${INPUT_ORGANIZATION:-}" ] || export LACE_ORGANIZATION="$INPUT_ORGANIZATION"
[ -z "${INPUT_TEAM:-}" ] || export LACE_TEAM="$INPUT_TEAM"

lace ci credential --connection "$INPUT_CONNECTION" --identity "$INPUT_IDENTITY" --kubeconfig "$INPUT_KUBECONFIG"

# On a cluster Lace reaches through its connector, the relay writes its proxy
# into the kubeconfig and its log where --log names, and outlives this step:
# it ends with the job. On one reached directly it writes nothing, no log
# among it, and exits 0. A relay that cannot start fails this step with its
# reason and its log, before the kubeconfig is made the job's.
lace ci relay --kubeconfig "$INPUT_KUBECONFIG" --log "$CI_CREDENTIAL_RELAY_LOG"
if [ -e "$CI_CREDENTIAL_RELAY_LOG" ]; then
  echo "ci-credential: the relay's log is ${CI_CREDENTIAL_RELAY_LOG}"
fi

# kubectl and helm read KUBECONFIG; Terraform's Kubernetes and Helm
# providers read KUBE_CONFIG_PATH and not KUBECONFIG.
echo "KUBECONFIG=${INPUT_KUBECONFIG}" >> "$GITHUB_ENV"
echo "KUBE_CONFIG_PATH=${INPUT_KUBECONFIG}" >> "$GITHUB_ENV"
echo "kubeconfig=${INPUT_KUBECONFIG}" >> "$GITHUB_OUTPUT"
echo "ci-credential: this job's kubeconfig is ${INPUT_KUBECONFIG}"
