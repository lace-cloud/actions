#!/usr/bin/env bash
# The ci-credential action's post step, which post.mjs runs with bash when
# the job ends, whether it passed, failed or was cancelled: `lace ci end`,
# which ends every CI credential Lace issued to this job, whether or not the
# job kept it. Its words and exit code are the step's.
#
# The lace is the one the main step installed, whose directory it wrote to
# the step's state before it asked for any credential (STATE_lace_bin). With
# none, the main step stopped before it could ask, and there is nothing to
# end.
#
# Only the job's first use of the action ends the job's credentials: its main
# step wrote ends=job to its state (credential.sh), and its post runs after
# the post of every later step. A later use's post ends nothing.
#
# Inputs, from the runner (run.mjs adds INPUT_API_URL for INPUT_API-URL):
#   STATE_lace_bin  the directory of the lace the main step installed, or empty
#   STATE_ends      job for the job's first use, else empty
#   INPUT_API_URL   the Lace API the credentials were asked of

set -euo pipefail

if [ -z "${STATE_lace_bin:-}" ]; then
  echo "::notice::ci-credential: the sign-in step installed no lace, so it took no CI credential; nothing to end."
  exit 0
fi

if [ "${STATE_ends:-}" != job ]; then
  echo "::notice::ci-credential: the job's first use of this action ends the job's CI credentials, this use's among them, in its own last step, which runs after this one."
  exit 0
fi

export PATH="${STATE_lace_bin}:${PATH}"
export LACE_AUTH_URL="$INPUT_API_URL"

lace ci end
