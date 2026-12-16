#!/usr/bin/env bash

#
#--- Configure and run update_par.py to regenerate the Dumps alert parameter (.par) files.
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
#: DUMPS_PROCESS_ROOT is set. Execute in the scripts directory of the Dumps processing root.
cd "${DUMPS_PROCESS_ROOT}/scripts"

#: Source the environment variables from the .env file if it exists
#: (OP_LIMITS_DATABASE and ACIS_THERMAL_LIMITS point update_par.py at the synced copies in external/)
ENV_FILE="${DUMPS_PROCESS_ROOT}/instance/.env"
if [[ -f "${ENV_FILE}" ]]; then
    source "${ENV_FILE}"
fi

python update_par.py "$@"
