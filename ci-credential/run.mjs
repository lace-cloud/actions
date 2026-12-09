// Runs one of the ci-credential action's steps: bash with a script beside
// this file, in the step's environment, on every runner. main.mjs and
// post.mjs are its callers. It uses node's built-ins alone, so the published
// folder is the source and there is nothing to build.
//
// The runner names an input INPUT_<NAME>, uppercased with its hyphens kept
// (actions/runner v2.338.2 src/Runner.Worker/Handlers/Handler.cs:185), so
// `api-url` arrives as INPUT_API-URL, which bash cannot read: the step also
// gets each such input under its name with `_` for `-` (INPUT_API_URL).
//
// The runner cancels a step with SIGINT, then SIGTERM 7.5 s later, then a
// kill 2.5 s after that. On Linux and macOS each goes to the step's entry
// process alone; on Windows the first two are console control events, which
// reach every process on the console, and the kill takes the whole tree
// (actions/runner v2.338.2 src/Runner.Sdk/ProcessInvoker.cs:32-33, :443-482,
// :560-566, :594-633; GenerateConsoleCtrlEvent, MicrosoftDocs/Console-Docs
// docs/generateconsolectrlevent.md:60). lace cancels its request at the
// first signal it receives, and Lace records a credential as issued before
// it answers, so a signal that reached a request in flight would leave a
// credential Lace issued and the job never kept. So:
// - On Linux and macOS bash leads a process group of its own (`detached`),
//   which the runner's SIGINT does not reach. Node ignores the SIGINT and
//   waits: the request runs on, bounded by the CLI's own timeout, and is
//   answered and kept before the post step runs. The SIGTERM is passed to
//   the group, so bash and lace end with the step instead of outliving the
//   kill, which reaches node alone.
// - On Windows a detached child gets a console of its own, which the
//   runner's events would miss (nodejs/node v24.11.1 doc/api/child_process.md
//   :922-929), so bash shares node's console and lace receives CTRL_C itself.
//   Node cannot signal a process group there (doc/api/process.md:2736-2737);
//   it listens on SIGINT and SIGBREAK only so that it keeps waiting for bash.
// A listener on a signal removes node's default of exiting on it
// (doc/api/process.md:774-777).

import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const WINDOWS = process.platform === 'win32';

/** The step's environment and `extraEnv`, each hyphenated input also under its name with `_` for `-`. */
function stepEnvironment(extraEnv) {
  const env = { ...process.env, ...extraEnv };
  for (const [name, value] of Object.entries(env)) {
    if (name.startsWith('INPUT_') && name.includes('-')) env[name.replaceAll('-', '_')] = value;
  }
  return env;
}

/**
 * Runs `script`, a file beside this one, with bash, in the step's
 * environment and `extraEnv`, and exits with its exit code: 1 when a signal
 * ended it, or when bash could not be started.
 */
export function run(script, extraEnv = {}) {
  // bash takes the script's path with forward slashes on every runner.
  const file = path.join(HERE, script).split(path.sep).join('/');
  const child = spawn('bash', [file], {
    env: stepEnvironment(extraEnv),
    stdio: 'inherit',
    detached: !WINDOWS,
  });
  child.on('error', (error) => {
    console.error(
      `::error::ci-credential: could not run bash (${error.message}). This action runs its steps with bash; run it where bash is on PATH.`,
    );
    process.exit(1);
  });
  child.on('exit', (code) => process.exit(code ?? 1));

  if (WINDOWS) {
    process.on('SIGINT', () => {});
    process.on('SIGBREAK', () => {});
    return;
  }
  process.on('SIGINT', () => {});
  process.on('SIGTERM', () => {
    // A bash that never started leads no group.
    if (child.pid === undefined) return;
    try {
      process.kill(-child.pid, 'SIGTERM');
    } catch (error) {
      // The group has already exited.
      if (error.code !== 'ESRCH') throw error;
    }
  });
}
