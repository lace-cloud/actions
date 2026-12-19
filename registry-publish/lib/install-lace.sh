# shellcheck shell=bash
# Installs a signed lace CLI release for every Lace action: fetches the
# release's installer for this runner's platform and its minisign signature
# from releases.lace.cloud, refuses to run the installer unless the signature
# verifies under the embedded release-signing key and its trusted comment
# names exactly these bytes, then runs it for one pinned version and puts the
# install directory on this shell's PATH.
#
# One entry per platform, keyed by `uname -s` as the CLI installer,
# https://releases.lace.cloud/install.sh, keys it:
#   Linux, Darwin             install.sh, run by sh
#   MINGW*, MSYS*, CYGWIN*    install.ps1, run by PowerShell (pwsh when it is
#                             on PATH, else powershell, GitHub's own rule for
#                             a PowerShell step), with the per-process
#                             execution policy Bypass: the minisign check
#                             below and the installer's own check of every
#                             object it fetches are what admit it
# Everything else is shared: the pin and key checks, curl, minisign, the
# signature loop and its words, and the checks after the install. An Intel
# Mac is refused first, before any check or download, in the CLI installer's
# own words: no CLI is published for it.
#
# Sourced, not executed — no shebang. Each action's script sources it and
# calls install_lace in-process, so the PATH it exports is the PATH the rest
# of the script runs `lace` under.
#
# install_lace installs the release this copy of the action was published
# with (PINNED_VERSION) into $RUNNER_TEMP/lace-bin. No caller input names
# another: the scripts that call lace were checked against that release's
# command tree before it was published, and a release nothing checked is
# not one they may run. A lace already there that reports the pin is the one
# an earlier step of this job installed and verified, so it is reused and
# nothing is fetched: a second use of an action in one job finds it while the
# first use's relay may still run it, and on Windows install.ps1 cannot
# replace a lace.exe that is running.
# LACE_BASE_URL overrides the release origin, for the fixture tests only.
#
# Fail-closed throughout: every failure exits non-zero with the reason.
#
# Two values are written into this file when its action is published:
# PINNED_VERSION below, the lace release the action installs, and
# MINISIGN_PUBKEY, Lace's release-signing public key, which
# https://lace.cloud/release-signing.pub serves. The installers at
# releases.lace.cloud embed the same key, as this file does, because each runs
# where nothing beside it holds the key. The guards in install_lace refuse an
# unrendered copy rather than treating a placeholder as a version or a key.

PINNED_VERSION="v2.83.0"
MINISIGN_PUBKEY="RWQ1lQVwyfRwZoE5kuVWWrqbg7FTBd6GS4O7VOFp2i8CDpSwvFMIRR/H"

install_lace() {
  local base_url version runner_temp install_dir workdir sudo_cmd digest expected actual installed
  local pair_attempts pair_attempt pair_reason verify_rc os installer ps temp_uid temp_gid

  base_url="${LACE_BASE_URL:-https://releases.lace.cloud}"
  workdir=""

  die() {
    rm -rf "$workdir"
    echo "::error::install-lace: $*" >&2
    exit 1
  }

  # No CLI is published for an Intel Mac: refused before any check or
  # download, in the CLI installer's own words.
  os="$(uname -s)"
  if [ "$os" = Darwin ]; then
    case "$(uname -m)" in
      x86_64 | amd64)
        die "No lace CLI is published for an Intel Mac (darwin/amd64): Lace publishes it for Linux, macOS on Apple silicon and Windows."
        ;;
    esac
  fi
  case "$os" in
    Linux | Darwin) installer=install.sh ;;
    MINGW* | MSYS* | CYGWIN*) installer=install.ps1 ;;
    *) die "unsupported OS: ${os}" ;;
  esac

  [ "$MINISIGN_PUBKEY" != "@LACE_RELEASE_SIGNING_PUBKEY@" ] \
    || die "this install-lace.sh is an unrendered template (MINISIGN_PUBKEY is still the placeholder) — use a published release of the action"
  [ "$PINNED_VERSION" != "@LACE_CLI_VERSION@" ] \
    || die "this install-lace.sh is an unrendered template (PINNED_VERSION is still the placeholder) — use a published release of the action"

  version="$PINNED_VERSION"
  [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "version '${version}' is not a plain vX.Y.Z"

  runner_temp="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
  # A Windows runner's RUNNER_TEMP is a Windows path: this shell's PATH takes
  # its POSIX form, and install.ps1 its Windows form (below). cygpath comes
  # with Git for Windows' bash.
  if [ "$installer" = install.ps1 ]; then
    runner_temp="$(cygpath -u "$runner_temp")"
  fi
  install_dir="${runner_temp}/lace-bin"

  # The install directory goes first on PATH before anything is read from
  # it: the checks below and every later `lace` run the lace on PATH, which
  # must be the one in it. Assigning PATH clears bash's command hash, so the
  # first `lace` below is found afresh. A lace there is reused only under a
  # runner's RUNNER_TEMP, which the runner empties at the beginning and end
  # of each job ("Variables reference",
  # https://docs.github.com/en/actions/reference/workflows-and-actions/variables),
  # so it is one an earlier step of this job installed.
  export PATH="${install_dir}:${PATH}"
  if [ -n "${RUNNER_TEMP:-}" ] && [ "$(command -v lace)" = "${install_dir}/lace" ]; then
    installed="$(lace version)"
    if [ "$installed" = "lace ${version}" ]; then
      echo "install-lace: lace ${version} is already installed in ${install_dir}, by an earlier step of this job"
      return 0
    fi
  fi

  command -v curl >/dev/null 2>&1 \
    || die "curl is required — in a container job, install curl before this step"

  # Both installers verify every release object with minisign and refuse
  # without it, so a runner that lacks it gets it here. A job running as
  # root, as a container job usually does, has no sudo to call.
  if ! command -v minisign >/dev/null 2>&1; then
    command -v apt-get >/dev/null 2>&1 \
      || die "minisign is not installed and apt-get is not available to install it — put minisign (https://github.com/jedisct1/minisign) on PATH before this step"
    sudo_cmd=""
    if [ "$(id -u)" -ne 0 ]; then
      sudo_cmd="sudo"
    fi
    $sudo_cmd apt-get update
    $sudo_cmd apt-get install -y minisign
  fi

  # This file runs with nothing beside it to source, so it carries its own
  # digest helper; a missing tool is the caller's `|| die`.
  sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum "$1" | cut -d' ' -f1
    elif command -v shasum >/dev/null 2>&1; then
      shasum -a 256 "$1" | cut -d' ' -f1
    else
      return 1
    fi
  }

  install_lace_fetch() {
    curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors --max-time 180 \
      -H 'Cache-Control: no-cache' "$1" -o "$2"
  }

  workdir="$(mktemp -d)"

  # The two CDN objects can come from different publishes. Re-fetch both
  # after a verification failure; no installer runs without a verified pair.
  pair_attempts=3
  pair_attempt=1
  while :; do
    install_lace_fetch "${base_url}/${installer}" "${workdir}/${installer}" \
      || die "could not download ${base_url}/${installer}"
    install_lace_fetch "${base_url}/${installer}.minisig" "${workdir}/${installer}.minisig" \
      || die "could not download ${base_url}/${installer}.minisig — refusing to run an installer with no signature"

    # The trusted comment is "<installer> <sha256 of the signed bytes>", the
    # comment Lace's release signing writes on every release object:
    # minisign binds content only, so without comparing it a
    # validly-signed object for something else could be served at this URL.
    # Full equality, never a prefix — the same rule the installers hold every
    # release object to.
    digest="$(sha256_of "${workdir}/${installer}")" \
      || die "could not compute the sha256 of ${installer} — neither sha256sum nor shasum is available"
    expected="${installer} ${digest}"
    verify_rc=0
    actual="$(minisign -V -Q -m "${workdir}/${installer}" -x "${workdir}/${installer}.minisig" -P "$MINISIGN_PUBKEY" 2>"${workdir}/minisign.err")" || verify_rc=$?
    if [ "$verify_rc" -eq 0 ] && [ "$actual" = "$expected" ]; then
      break
    fi
    if [ "$verify_rc" -eq 0 ]; then
      pair_reason="the signature on ${base_url}/${installer} is valid but its trusted comment reads '${actual}', not '${expected}' — a genuinely-signed object for something else is being served at this URL. Refusing to run it."
    else
      pair_reason="the signature on ${base_url}/${installer} does not verify under the release-signing key — refusing to run it. ($(cat "${workdir}/minisign.err"))"
    fi
    if [ "$pair_attempt" -ge "$pair_attempts" ]; then
      die "$pair_reason"
    fi
    echo "::notice::install-lace: the pair at ${base_url} does not verify together — it may be mid-replacement; reading it again (${pair_attempt} of ${pair_attempts})." >&2
    pair_attempt=$((pair_attempt + 1))
    sleep 3
  done

  # The install directory is on PATH (above) before the installer runs: each
  # warns about a directory that is not. The check runs the lace on PATH —
  # the one every later step runs — and first requires it to be the one just
  # installed.
  case "$installer" in
    install.sh)
      LACE_BASE_URL="$base_url" sh "${workdir}/install.sh" --version "$version" --install-dir "$install_dir"
      ;;
    install.ps1)
      ps=powershell
      if command -v pwsh >/dev/null 2>&1; then
        ps=pwsh
      fi
      LACE_VERSION="$version" LACE_INSTALL_DIR="$(cygpath -w "$install_dir")" LACE_BASE_URL="$base_url" \
        "$ps" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$(cygpath -w "${workdir}/install.ps1")"
      ;;
  esac
  [ "$(command -v lace)" = "${install_dir}/lace" ] \
    || die "lace on PATH is $(command -v lace), not ${install_dir}/lace"
  installed="$(lace version)"
  [ "$installed" = "lace ${version}" ] \
    || die "lace on PATH reports '${installed}', expected 'lace ${version}'"

  # A container job's steps run in its container, as root unless its image
  # names another user ("Workflow syntax", jobs.<job_id>.container,
  # https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax;
  # "The default user within a container is root (uid = 0)",
  # https://docs.docker.com/engine/containers/run/#user), while the runner
  # empties RUNNER_TEMP as its own user and leaves what that user may not
  # delete ("Variables reference"). An install directory root keeps would
  # outlive the job: a later job on the runner would find a lace another job
  # put there, and could not install its own. So a root install gives the
  # install directory and what it holds to the owner of RUNNER_TEMP, when
  # that owner is another user; only a Linux runner runs a container job
  # ("Workflow syntax"), so the Windows entry has nothing to give.
  if [ "$installer" = install.sh ] && [ -n "${RUNNER_TEMP:-}" ] && [ "$(id -u)" -eq 0 ]; then
    read -r _ _ temp_uid temp_gid _ < <(ls -nd -- "$runner_temp") \
      || die "could not read the owner of ${runner_temp}"
    if [ "$temp_uid" -ne 0 ]; then
      chown -R "${temp_uid}:${temp_gid}" "$install_dir" \
        || die "could not give ${install_dir} to the owner of ${runner_temp} (${temp_uid}:${temp_gid})"
    fi
  fi

  rm -rf "$workdir"
  echo "install-lace: lace ${version} installed in ${install_dir}"
}
