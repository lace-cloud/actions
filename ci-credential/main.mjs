// The ci-credential action's main step: credential.sh, given the
// kubeconfig's absolute path. An empty kubeconfig input is
// <RUNNER_TEMP>/kubeconfig; a relative one is taken from the step's working
// directory, the workspace, because a later step may run in another
// directory. path.resolve gives the host's own form, so on Windows a later
// pwsh or cmd step reads KUBECONFIG as a Windows path.

import path from 'node:path';
import { run } from './run.mjs';

const { INPUT_KUBECONFIG: input = '', RUNNER_TEMP: runnerTemp = '' } = process.env;

run('credential.sh', {
  INPUT_KUBECONFIG: path.resolve(input === '' ? path.join(runnerTemp, 'kubeconfig') : input),
});
