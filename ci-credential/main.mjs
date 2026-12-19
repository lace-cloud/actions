// The ci-credential action's main step: credential.sh, given the
// kubeconfig's absolute path and the path a relay it starts writes its log
// to. An empty kubeconfig input is <RUNNER_TEMP>/kubeconfig; a relative one
// is taken from the step's working directory, the workspace, because a later
// step may run in another directory. path.resolve gives the host's own form,
// so on Windows a later pwsh or cmd step reads KUBECONFIG as a Windows path.
// The relay's log is a file of this use's own in the job's temporary
// directory: a second use of the action in one job starts a second relay
// while the first still writes its log, and the same path would truncate it.

import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { run } from './run.mjs';

const { INPUT_KUBECONFIG: input = '', RUNNER_TEMP: runnerTemp = '' } = process.env;

run('credential.sh', {
  INPUT_KUBECONFIG: path.resolve(input === '' ? path.join(runnerTemp, 'kubeconfig') : input),
  CI_CREDENTIAL_RELAY_LOG: path.resolve(runnerTemp, `lace-ci-relay-${randomUUID()}.log`),
});
