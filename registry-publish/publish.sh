#!/usr/bin/env bash
# Publishes the registry artifacts a push changed. For each changed file it
# walks up to the nearest manifest.yaml and publishes that directory with
# `lace registry register`: a module is validated and registered with its
# tree, any other axis is registered by its manifest alone. Re-publishing
# unchanged content reports `unchanged`, so a re-run is safe.
#
# No Lace credential: each publish, and a module's `lace module validate
# --view publication` before it, carries the job's own GitHub Actions ID
# token, which Lace admits once an organization registered the job's
# repository, ref, workflow and, where named, environment as a trusted CI
# origin. Whichever of the two Lace refuses first for a job no registered
# origin admits presents the job to the organization the CLI acts for, for an
# admin to register; the job's next run then publishes.
#
# Inputs, from the action's env (action.yml maps them):
#   INPUT_ORGANIZATION  the organization to publish under, or empty, which
#                   leaves the job's own LACE_ORGANIZATION in force; read by the
#                   lace CLI as LACE_ORGANIZATION
#   LACE_AUTH_URL   the Lace API to publish to; read by the lace CLI
#   INPUT_PATH      one manifest directory to publish, instead of the changed ones
#   INPUT_VISIBILITY  the visibility every publish names (public or
#                   org_private), or empty, which names none: the origin's
#                   grant decides
#   INPUT_SKIP      patterns of the manifest directories another publisher
#                   publishes, separated by whitespace (skip_pattern_of): a
#                   changed directory one names is left out, and a path one
#                   names is refused; empty, none is
#   EVENT_NAME, CREATED, BEFORE, GITHUB_SHA   the triggering event
#
# Every manifest is tried: a refusal is recorded, the loop goes on, and the
# step fails at the end naming each refused manifest.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=SCRIPTDIR/../lib/manifests.sh
source "${HERE}/lib/manifests.sh"
# shellcheck source=SCRIPTDIR/../../lib/install-lace.sh
source "${HERE}/lib/install-lace.sh"

ZERO_SHA=0000000000000000000000000000000000000000

fail() {
  echo "::error::registry-publish: $*" >&2
  exit 1
}

# A pull_request run is refused at publish by design: that workflow can run
# a contributor's code, and its ID token must not be able to publish.
case "${EVENT_NAME:-}" in
  push | workflow_dispatch) ;;
  *) fail "this action runs on push or workflow_dispatch, not ${EVENT_NAME:-an unknown event}. A pull_request token cannot publish by design; use lace-cloud/actions/registry-check on pull requests." ;;
esac

# The OIDC token a module publish carries names GITHUB_SHA, so the tree
# published has to be that commit's: a checkout with `ref:` would publish
# a tree the token does not describe.
HEAD_SHA="$(git rev-parse HEAD)"
if [ "$HEAD_SHA" != "${GITHUB_SHA:-}" ]; then
  fail "the checked-out commit ${HEAD_SHA} is not the commit that triggered this run (${GITHUB_SHA:-unset}). Remove the ref: input from actions/checkout so the tree published is the tree the run's identity names."
fi

# The skip patterns, split on whitespace (spaces, tabs and the newlines of a
# block scalar); `read` expands no pattern against the files here.
SKIP=()
read -r -d '' -a SKIP <<<"${INPUT_SKIP:-}" || true

# skip_pattern_of <dir> — prints the skip pattern that names <dir>, a
# manifest directory's path from the repository's root, and succeeds; fails
# when none does. A pattern names a directory of as many `/`-separated
# segments as it has, each segment matching its own as a shell pattern does
# (`*` any characters, `?` one, `[...]` one of a set), so `*` never crosses a
# `/`: `modules/*/lace/*` names modules/aws/lace/deployment-role and not
# modules/aws/s3/bucket.
skip_pattern_of() {
  local pattern i matched
  local -a segments pattern_segments
  IFS=/ read -r -a segments <<<"$1"
  for pattern in ${SKIP[@]+"${SKIP[@]}"}; do
    IFS=/ read -r -a pattern_segments <<<"$pattern"
    [ "${#pattern_segments[@]}" -eq "${#segments[@]}" ] || continue
    matched=1
    for i in "${!pattern_segments[@]}"; do
      # shellcheck disable=SC2053 # the right side is a pattern by design
      if [[ ${segments[$i]} != ${pattern_segments[$i]} ]]; then
        matched=0
        break
      fi
    done
    if [ "$matched" -eq 1 ]; then
      printf '%s\n' "$pattern"
      return 0
    fi
  done
  return 1
}

LIST="$(mktemp)"
CHANGED="$(mktemp)"
trap 'rm -f "$LIST" "$CHANGED"' EXIT INT TERM

if [ -n "${INPUT_PATH:-}" ]; then
  dir="$(manifest_path_guard "$INPUT_PATH")" || exit 1
  # The directory's own path from the repository's root, whatever the input's
  # spelling (`./`, a repeated `/`), so a pattern meets the path it names.
  from_root="$(git -C "$dir" rev-parse --show-prefix)"
  from_root="${from_root%/}"
  if pattern="$(skip_pattern_of "$from_root")"; then
    fail "path '${INPUT_PATH}' is ${from_root}, which skip names (${pattern}): another publisher publishes it."
  fi
  printf '%s\0' "$dir" > "$LIST"
else
  if [ "$EVENT_NAME" != push ]; then
    fail "a ${EVENT_NAME} run publishes one directory: set path."
  fi
  # Only a push that has no earlier commit lists every manifest. Any other
  # failure to reach the commit the push started from is an error: reading
  # it as "everything changed" would republish the world, and as "nothing
  # changed" would publish nothing.
  if [ "${CREATED:-}" = true ] || [ "${BEFORE:-}" = "$ZERO_SHA" ]; then
    manifest_paths_all | manifest_dirs_of_paths > "$CHANGED"
  else
    [ -n "${BEFORE:-}" ] || fail "the push event names no before commit."
    manifest_ensure_commit "$BEFORE" "the commit this push started from" || exit 1
    manifest_paths_changed "$BEFORE" "$GITHUB_SHA" | manifest_dirs_of_paths > "$CHANGED"
  fi
fi

manifest_summary_start "Lace registry publish"

# keep_unskipped <dir> — adds a changed directory no skip pattern names to the
# list; one a pattern names is left out, its row saying who publishes it.
keep_unskipped() {
  local pattern
  if pattern="$(skip_pattern_of "$1")"; then
    echo "registry-publish: ${1} is left out: skip names it (${pattern}), so another publisher publishes it."
    manifest_summary_row "${1}/manifest.yaml" "$(manifest_top_level axis < "${1}/manifest.yaml")" "skipped: ${pattern}"
  else
    printf '%s\0' "$1" >> "$LIST"
  fi
}
if [ -z "${INPUT_PATH:-}" ]; then
  manifest_for_each "$CHANGED" keep_unskipped
  if [ -s "$CHANGED" ] && [ ! -s "$LIST" ]; then
    echo "registry-publish: skip names every manifest directory the push changed; nothing to publish."
    exit 0
  fi
fi

if [ ! -s "$LIST" ]; then
  echo "registry-publish: the push changed no manifest directory; nothing to publish."
  exit 0
fi

install_lace
use_provider_cache
# The input stands in the flag's place: set, it wins over the job's
# LACE_ORGANIZATION; empty, it leaves that in force.
[ -z "${INPUT_ORGANIZATION:-}" ] || export LACE_ORGANIZATION="$INPUT_ORGANIZATION"

REFUSED=""

# refuse <manifest> <axis> <why> — records a refusal and lets the loop go on.
refuse() {
  echo "::error file=${1}::${1} was not published: ${3}" >&2
  manifest_summary_row "$1" "$2" "refused: $3"
  REFUSED="${REFUSED}${1}"$'\n'
}

publish_one() {
  local d="$1" manifest axis readme rc
  manifest="${d}/manifest.yaml"
  axis="$(manifest_top_level axis < "$manifest")"
  readme="$(manifest_readme "$d")"

  # A module publishes its tree, so it is validated first and sent with
  # --path; every other axis sends the manifest alone, and the CLI refuses
  # an axis Lace does not have. A named visibility is sent with each publish
  # (the flag takes no empty value). Each invocation stands on its own line
  # so its argv is checked against the command tree.
  if [ "$axis" = module ]; then
    set +e
    lace module validate --view publication --path "$d"
    rc=$?
    set -e
    if [ "$rc" -ne 0 ]; then
      refuse "$manifest" "$axis" "lace module validate exited ${rc}"
      return 0
    fi
    set +e
    if [ -n "${INPUT_VISIBILITY:-}" ]; then
      lace registry register --axis module --manifest "$manifest" --path "$d" --readme "$readme" --visibility "$INPUT_VISIBILITY"
    else
      lace registry register --axis module --manifest "$manifest" --path "$d" --readme "$readme"
    fi
    rc=$?
    set -e
  else
    set +e
    if [ -n "${INPUT_VISIBILITY:-}" ]; then
      lace registry register --axis "$axis" --manifest "$manifest" --readme "$readme" --visibility "$INPUT_VISIBILITY"
    else
      lace registry register --axis "$axis" --manifest "$manifest" --readme "$readme"
    fi
    rc=$?
    set -e
  fi
  if [ "$rc" -ne 0 ]; then
    refuse "$manifest" "$axis" "lace registry register exited ${rc}"
    return 0
  fi
  manifest_summary_row "$manifest" "$axis" "registered"
}

manifest_for_each "$LIST" publish_one

if [ -n "$REFUSED" ]; then
  fail "these manifests were refused: $(printf '%s' "$REFUSED" | tr '\n' ' ')"
fi
