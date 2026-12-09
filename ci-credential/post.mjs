// The ci-credential action's post step, which the runner runs when the job
// ends, whether it passed, failed or was cancelled (action.yml sets no
// post-if, whose default is always()): end.sh.

import { run } from './run.mjs';

run('end.sh');
