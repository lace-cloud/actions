#!/usr/bin/env bash
# Checks the registry artifacts a pull request changes, with no publish
# credential. Each changed manifest directory must pass three checks:
#
#   - a module must validate in Lace form with `lace module validate`,
#     resolving its lace.cloud/ children as its publication's audience does;
#     it runs first, so the certification the next check reads is the one it
#     just wrote;
#   - its manifest.yaml and README go through `lace registry validate`, the
#     validator the registry's publish runs, so the check refuses exactly what
#     a publish refuses for the manifest's content;
#   - its version must stand where a publish of this content succeeds:
#     `lace registry validate --standing` asks the registry, by the comparison
#     its publish makes, whether it holds no release at the version (`free`)
#     or holds this very content (`same`, which a publish answers
#     `unchanged`), and both pass; a release of other content (`other`) and a
#     version the Registry withdrew (`withdrawn`) are refused, whatever the
#     base branch declares, as a publish refuses them. A module's content is
#     its tree, its Bundle and its lockfile beside the manifest, which the
#     CLI reads as its publish would send them. The identity and version are
#     the ones the validator read from the manifest (its `-o json` answer),
#     the publish's own parse. A module's identity is its author, name and
#     system (bundle.system), each system with its own versions; any other
#     axis's is its axis, author and name.
#
# A module that fails its validation is still checked by the registry's
# validator, without its standing: its tree has no certification to send.
#
# The audience is the visibility the manifests publish with. `public` needs
# no credential: the Registry answers anyone for its public releases, so
# every registry read carries none (`--view public`) and a public module's org-private child is
# refused here, by name. `org_private` reads the organization's private rows,
# so it needs the organization's read-only service token, and the check fails
# up front without one.
#
# Inputs, from the action's env (action.yml maps them):
#   INPUT_TOKEN    read-only service token, or empty, which leaves the job's own
#                  LACE_TOKEN in force; read by the lace CLI as LACE_TOKEN,
#                  required for org_private, sent by no public call
#   LACE_AUTH_URL  the Lace API whose registry and validator are asked; read by the lace CLI
#   VISIBILITY     public | org_private (the registry's visibility the manifests publish with)
#   EVENT_NAME, BASE (the pull request's base commit), GITHUB_SHA
#
# Every changed manifest is checked: a failure is recorded, the loop goes
# on, and the step fails at the end naming each failed manifest.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=SCRIPTDIR/../lib/manifests.sh
source "${HERE}/lib/manifests.sh"
# shellcheck source=SCRIPTDIR/../../lib/install-lace.sh
source "${HERE}/lib/install-lace.sh"

fail() {
  echo "::error::registry-check: $*" >&2
  exit 1
}

# The input stands in the flag's place: set, it wins over the job's
# LACE_TOKEN; empty, it leaves that in force.
[ -z "${INPUT_TOKEN:-}" ] || export LACE_TOKEN="$INPUT_TOKEN"

VISIBILITY="${VISIBILITY:-public}"
case "$VISIBILITY" in
  public) ;;
  org_private)
    [ -n "${LACE_TOKEN:-}" ] \
      || fail "visibility org_private needs the token input, or the job's LACE_TOKEN: a read-only service token of the publishing organization (registry:read), so the check can read the organization's private releases. with: token: \${{ secrets.LACE_READ_TOKEN }}"
    ;;
  *) fail "visibility must be 'public' or 'org_private', not '${VISIBILITY}'." ;;
esac

if [ "${EVENT_NAME:-}" != pull_request ]; then
  fail "this action runs on pull_request, not ${EVENT_NAME:-an unknown event}; publishing is lace-cloud/actions/registry-publish."
fi
[ -n "${BASE:-}" ] || fail "the pull_request event names no base commit."
command -v jq >/dev/null 2>&1 \
  || fail "jq is required to read the registry's answers — in a container job, install jq (and curl) before this step"

# A base this clone cannot reach is an error, never "nothing changed".
manifest_ensure_commit "$BASE" "the pull request's base commit" || exit 1

LIST="$(mktemp)"
trap 'rm -f "$LIST"' EXIT INT TERM
manifest_paths_changed "$BASE" "$GITHUB_SHA" | manifest_dirs_of_paths > "$LIST"

manifest_summary_start "Lace registry check"

if [ ! -s "$LIST" ]; then
  echo "registry-check: the pull request changes no manifest directory; nothing to check."
  exit 0
fi

install_lace
use_provider_cache

FAILED=""

# version_stands <manifest> <validated> — prints the summary result and
# succeeds when the version of the release the validator accepted stands
# where a publish of this content succeeds (`free`, or `same`, which it
# notes in the log); otherwise prints the summary result and annotates the
# manifest.
# <validated> is the manifest's `lace registry validate --standing -o json`
# answer: the release the publish would publish as the server parsed the
# manifest, its axis, author, name, version and, for a module, system (null
# on every other axis), so the identity named is the publish's whatever the
# YAML's style (`bundle: {system: aws}` reads as a block does: a node's style
# "is a presentation detail and is not reflected in the serialization tree or
# representation graph", https://yaml.org/spec/1.2.2/#3231-node-styles), and
# its standing. A module is named by its address,
# lace.cloud/<author>/<name>/<system>; any other axis by <axis>/<author>/<name>.
version_stands() {
  local manifest="$1" validated="$2" axis author name version system identity standing
  # jq -e exits 1 when its last output is false or null
  # (https://jqlang.org/manual/v1.7/#invoking-jq, --exit-status), so a
  # missing field, or a module's null system, is an answer naming no release,
  # and a missing standing one that does not say where it stands: a version is
  # never read as free from a document that does not say.
  if ! axis="$(printf '%s' "$validated" | jq -er .axis)" \
    || ! author="$(printf '%s' "$validated" | jq -er .author)" \
    || ! name="$(printf '%s' "$validated" | jq -er .name)" \
    || ! version="$(printf '%s' "$validated" | jq -er .version)" \
    || { [ "$axis" = module ] && ! system="$(printf '%s' "$validated" | jq -er .system)"; } \
    || ! standing="$(printf '%s' "$validated" | jq -er .standing)"; then
    printf '%s\n' "$validated" >&2
    echo "::error file=${manifest}::the registry validator's answer for ${manifest}, in the log above, names no release and standing the check can read." >&2
    echo "failed: unreadable validate answer"
    return 1
  fi
  identity="${axis}/${author}/${name}"
  if [ "$axis" = module ]; then
    identity="lace.cloud/${author}/${name}/${system}"
  fi
  case "$standing" in
    free)
      echo "ok"
      ;;
    same)
      echo "registry-check: ${manifest} declares version ${version} of ${identity}, which the registry already holds with this same content; its publish answers unchanged." >&2
      echo "ok: already published with this content"
      ;;
    other)
      echo "::error file=${manifest}::$(dirname "$manifest") changed but ${manifest} declares version ${version} of ${identity}, which the registry already holds with other content, or under the other visibility. A changed directory must carry a version the registry holds with its same content, or one it does not hold and has not withdrawn." >&2
      echo "failed: version ${version} already published with other content"
      return 1
      ;;
    withdrawn)
      echo "::error file=${manifest}::$(dirname "$manifest") changed but ${manifest} declares version ${version} of ${identity}, which the Registry withdrew: it was published once, its release is no longer in the Registry, and it cannot be published again. A changed directory must carry a version the registry holds with its same content, or one it does not hold and has not withdrawn." >&2
      echo "failed: version ${version} withdrawn"
      return 1
      ;;
    *)
      printf '%s\n' "$validated" >&2
      echo "::error file=${manifest}::the registry validator's answer for ${manifest}, in the log above, names a standing the check does not know: ${standing}." >&2
      echo "failed: unreadable validate answer"
      return 1
      ;;
  esac
}

# check_one <dir> — records whether the directory passes and lets the loop
# go on to the next one.
check_one() {
  local d="$1" manifest axis readme validated verdict rc problems=0 result="ok" standing=yes
  manifest="${d}/manifest.yaml"
  axis="$(manifest_top_level axis < "$manifest")"
  readme="$(manifest_readme "$d")"

  if [ "$axis" = module ]; then
    set +e
    if [ "$VISIBILITY" = public ]; then
      lace module validate --view public --path "$d"
    else
      lace module validate --path "$d"
    fi
    rc=$?
    set -e
    if [ "$rc" -ne 0 ]; then
      problems=1
      standing=no
      result="failed: module validate exited ${rc}"
    else
      verdict="$(jq -r .verdict "${d}/.lace/verdict.json")"
      if [ "$verdict" != already-lace-style ]; then
        echo "::error file=${manifest}::${d} validates as '${verdict}', not already-lace-style; the lace module validate report above names why and what resolves it." >&2
        problems=1
        standing=no
        result="failed: certification ${verdict}"
      fi
    fi
  fi

  # The refusal's message is the CLI's own and sits in the log above the
  # annotation: under -o json the CLI reports to stderr, and writes to stdout
  # its answer, the release it accepted and where it stands, or on a refusal
  # the failure document, which the check does not read. Each invocation is
  # the whole of its line, so its argv is checked against the command tree.
  set +e
  if [ "$standing" = yes ]; then
    validated="$(lace registry validate --visibility "$VISIBILITY" --axis "$axis" --manifest "$manifest" --readme "$readme" --standing -o json)"
  else
    validated="$(lace registry validate --visibility "$VISIBILITY" --axis "$axis" --manifest "$manifest" --readme "$readme" -o json)"
  fi
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    echo "::error file=${manifest}::${manifest} was refused by the registry validator (exit ${rc}); the CLI's message is in the log above." >&2
    problems=1
    result="failed: registry validate exited ${rc}"
  # The standing is read under the identity the validator just accepted; a
  # directory reaching it has passed every check before it.
  elif [ "$standing" = yes ] && ! result="$(version_stands "$manifest" "$validated")"; then
    problems=1
  fi

  if [ "$problems" -eq 1 ]; then
    FAILED="${FAILED}${manifest}"$'\n'
  fi
  manifest_summary_row "$manifest" "$axis" "$result"
}

manifest_for_each "$LIST" check_one

if [ -n "$FAILED" ]; then
  fail "these manifests failed the check: $(printf '%s' "$FAILED" | tr '\n' ' ')"
fi
