#!/usr/bin/env bash

#
#--- Pull up-to-date copies of the external limit files used by update_par.py
#--- (op_limits.db and MSID_Limits.txt) from the NFS system that hosts them
#--- into <DUMPS_PROCESS_ROOT>/external/.
#

#: Fail if any command fails, if any variable is unset, and if any command in a pipeline fails
set -euo pipefail
#: Determine the software root directory for the Dumps processing scripts
if [[ -z "${DUMPS_PROCESS_ROOT:-}" ]]; then
    #: If the DUMPS_PROCESS_ROOT environment variable is not set, then set it to the parent directory of the running script's directory.
    #: Assume the script resides in:
    #:   <DUMPS_PROCESS_ROOT>/scripts/
    #: In an installation, scripts/ is a symlink to <DUMPS_PROCESS_ROOT>/releases/<X.Y.Z>/scripts/.
    #: Resolve the physical path, then step back out of the releases directory if present.
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
    DUMPS_PROCESS_ROOT="$(dirname "${SCRIPT_DIR}")"
    if [[ "$(basename "$(dirname "${DUMPS_PROCESS_ROOT}")")" == "releases" ]]; then
        DUMPS_PROCESS_ROOT="$(dirname "$(dirname "${DUMPS_PROCESS_ROOT}")")"
    fi
    export DUMPS_PROCESS_ROOT
fi

#: Source the environment variables from the .env file if it exists
ENV_FILE="${DUMPS_PROCESS_ROOT}/instance/.env"
if [[ -f "${ENV_FILE}" ]]; then
    source "${ENV_FILE}"
fi

#: Source host and paths. An empty EXTERNAL_SYNC_HOST copies from the local filesystem,
#: for a machine that mounts the source NFS directly.
EXTERNAL_SYNC_HOST="${EXTERNAL_SYNC_HOST:-}"
EXTERNAL_SYNC_KEY="${EXTERNAL_SYNC_KEY:-${HOME}/.ssh/dumps_sync}"
REMOTE_OP_LIMITS_DATABASE="${REMOTE_OP_LIMITS_DATABASE:-/data/mta/Script/MSID_limit/op_limits.db}"
REMOTE_ACIS_THERMAL_LIMITS="${REMOTE_ACIS_THERMAL_LIMITS:-/proj/web-cxc/htdocs/acis/Thermal/MSID_Limits.txt}"
EXTERNAL_DIR="${DUMPS_PROCESS_ROOT}/external"
mkdir -p "${EXTERNAL_DIR}"

#: rsync writes each file under a temporary name and renames it into place, so update_par.py
#: never reads a partial copy. Unchanged files are skipped. On failure the previous copies are kept.
#: --copy-links: MSID_Limits.txt is a symlink to a versioned file (e.g. MSID_Limits_V3.9.txt); copy its content.
RSYNC_OPTS=(-a --copy-links --timeout=60 --itemize-changes)
if [[ -n "${EXTERNAL_SYNC_HOST}" ]]; then
    SSH_CMD="ssh -o BatchMode=yes -o ConnectTimeout=30"
    if [[ -f "${EXTERNAL_SYNC_KEY}" ]]; then
        SSH_CMD+=" -i ${EXTERNAL_SYNC_KEY}"
    fi
    SOURCES=("${EXTERNAL_SYNC_HOST}:${REMOTE_OP_LIMITS_DATABASE}" "${EXTERNAL_SYNC_HOST}:${REMOTE_ACIS_THERMAL_LIMITS}")
    RSYNC_OPTS+=(-e "${SSH_CMD}")
else
    SOURCES=("${REMOTE_OP_LIMITS_DATABASE}" "${REMOTE_ACIS_THERMAL_LIMITS}")
fi

echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") sync_external: ${SOURCES[*]} -> ${EXTERNAL_DIR}/"
if ! rsync "${RSYNC_OPTS[@]}" "${SOURCES[@]}" "${EXTERNAL_DIR}/"; then
    echo "sync_external: ERROR rsync failed; keeping the existing copies in ${EXTERNAL_DIR}" >&2
    exit 1
fi
