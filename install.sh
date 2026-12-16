#!/usr/bin/env bash

#: ANSI terminal colors
RED='\033[1;31m'
YELLOW='\033[1;33m'
GREEN='\033[1;32m'
NC='\033[0m' # No Color

#: Bash protective measures
set -euo pipefail

#: Set and change to the source code directory
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Set the version variables
source "$SOURCE_DIR/version.conf"
#: Build ISO 8601 timestamp
BUILD=$(date -u +"%Y%m%dT%H%M%SZ")

#: Define the primary and secondary locations. Alwasy consult what is actually running on MTA systems for determining primary and secondary installations.
PRIMARY_DIR="/data/mtaocc/dumps"
SECONDARY_DIR="/data/mta/Script/Dumps"

usage() {
    cat <<EOF
MTA Dumps Parsing Installer
Version: ${VERSION}
Usage:
    $0 <install_path>
    $0 {primary|secondary}

Arguments:
    primary     Install to primary directory ${PRIMARY_DIR}
    secondary   Install to secondary directory ${SECONDARY_DIR}
    install_path
                Install to an arbitrary directory

Examples:
    $0 primary
    $0 secondary
    $0 \$HOME/Dumps

Options:
    -h, --help  Show this help message

EOF
}


#: If more than one argument, then run the usage function for the help page
if [[ $# -eq 0 ]]; then
    usage
    exit 1
fi

case "$1" in
    -h|--help)
        usage
        exit 0
        ;;
    primary)
        SCRIPT_ROOT="${PRIMARY_DIR}"
        ;;
    secondary)
        SCRIPT_ROOT="${SECONDARY_DIR}"
        ;;
    *)
        SCRIPT_ROOT="$1"
        ;;
esac

#: Releases are installed per full MAJOR.MINOR.PATCH version
if [[ ! "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo -e "${RED}ERROR:${NC} VERSION='${VERSION}' in version.conf is not of the form MAJOR.MINOR.PATCH"
    exit 1
fi

# Expand relative paths to absolute paths
SCRIPT_ROOT="$(realpath -m "${SCRIPT_ROOT}")"
RELEASES_DIR="${SCRIPT_ROOT}/releases"
RELEASE_DIR="${RELEASES_DIR}/${VERSION}"
SCRIPTS_LINK="${SCRIPT_ROOT}/scripts"

#: Layout of an installation:
#:   <SCRIPT_ROOT>/releases/<X.Y.Z>/            one directory per installed version
#:   <SCRIPT_ROOT>/scripts -> releases/<X.Y.Z>/scripts
#:   <SCRIPT_ROOT>/{state,parameter,data,tracelog,reports,instance,external}/   shared by all releases
#: An installation made before the releases layout has a real scripts/ directory holding state/ and parameter/.
#: Do not move state files automatically; stop and tell the installer how to migrate.
if [[ -e "${SCRIPTS_LINK}" && ! -L "${SCRIPTS_LINK}" ]]; then
    echo -e "${RED}=================================================================${NC}"
    echo -e "${RED}EXISTING INSTALLATION USES THE OLD DIRECTORY LAYOUT${NC}"
    echo -e "${RED}=================================================================${NC}"
    echo
    echo "${SCRIPTS_LINK} is a real directory, not a symlink to a release."
    echo "Nothing has been changed. Migrate the installation by hand, then rerun this installer:"
    echo
    echo "    cd ${SCRIPT_ROOT}"
    echo "    mkdir -p state parameter"
    echo "    mv scripts/state/* state/            # processed_dumps.json, processed_tracelogs.json"
    echo "    mv scripts/parameter/* parameter/    # *.par files"
    echo "    mv scripts scripts.old               # remove once the new install is verified"
    echo
    exit 1
fi

#: Record which release is active before this install, for the rollback note
PREVIOUS_RELEASE=""
if [[ -L "${SCRIPTS_LINK}" ]]; then
    PREVIOUS_RELEASE="$(basename "$(dirname "$(readlink "${SCRIPTS_LINK}")")")"
fi

if [[ -d "${RELEASE_DIR}" ]]; then
    echo -e "${YELLOW}Release ${VERSION} is already installed. Refreshing it in place:${NC} ${RELEASE_DIR}"
fi
mkdir -p "${RELEASE_DIR}"

#: Run the source code rsync into the release directory
rsync \
    -av \
    --delete \
    --times \
    --exclude-from="${SOURCE_DIR}/deploy-exclude.txt" \
    "${SOURCE_DIR}/" \
    "${RELEASE_DIR}/"

echo "${VERSION}+${BUILD}" > "${RELEASE_DIR}/.version"

#: Point scripts/ at the new release. Build the link under a temporary name, then rename it over the
#: old link so a running cron job never finds scripts/ missing. The relative target keeps the
#: installation valid if SCRIPT_ROOT is moved or copied.
TMP_LINK="${SCRIPT_ROOT}/.scripts.tmp.$$"
ln -sfn "releases/${VERSION}/scripts" "${TMP_LINK}"
mv -Tf "${TMP_LINK}" "${SCRIPTS_LINK}"

#: Create the runtime directories shared by all releases
mkdir -p "${SCRIPT_ROOT}"/{state,parameter,data,tracelog,reports,instance,external}

#: Inform the installer of the installed releases. Removal of older releases is a manual decision.
echo
echo -e "${YELLOW}=================================================================${NC}"
echo -e "${YELLOW}RELEASE REVIEW${NC}"
echo -e "${YELLOW}=================================================================${NC}"
echo
echo "Installed releases in ${RELEASES_DIR}:"
for release in $(ls -1 "${RELEASES_DIR}" | sort -V); do
    marker=""
    [[ "${release}" == "${VERSION}" ]] && marker="   (active)"
    [[ -n "${PREVIOUS_RELEASE}" && "${release}" == "${PREVIOUS_RELEASE}" && "${release}" != "${VERSION}" ]] && marker="   (previously active)"
    echo "    ${release}${marker}"
done
echo
echo "Check the installed location and decide whether to manually remove older releases, e.g."
echo "    rm -rf ${RELEASES_DIR}/<X.Y.Z>"
echo "Do not remove the active release."
if [[ -n "${PREVIOUS_RELEASE}" && "${PREVIOUS_RELEASE}" != "${VERSION}" ]]; then
    echo
    echo "To roll back to the previously active release:"
    echo "    ln -sfn releases/${PREVIOUS_RELEASE}/scripts ${SCRIPTS_LINK}"
fi
echo

#: Collect every manual step into one list, printed last so the installer sees them all on one screen.
#: state/ and parameter/ are shared by all releases, so these normally only fire for a new SCRIPT_ROOT.
#: processed_tracelogs.json is not checked: cleanup_tracelog.py and dumps_alert_monitor.pl both create it
#: when missing, and its keys are paths under this installation's tracelog/, so a copy from elsewhere is of no use.
ACTIONS=()

if [[ ! -f "${SCRIPT_ROOT}/state/processed_dumps.json" ]]; then
    ACTIONS+=("Missing state/processed_dumps.json; Run init_processed_dumps.py,
   recording every Dump file now in the source directory as processed:
     ${YELLOW}python3 ${SOURCE_DIR}/init_processed_dumps.py ${SCRIPT_ROOT}${NC}
   or copy state/processed_dumps.json from ${PRIMARY_DIR} or ${SECONDARY_DIR}.\n")
fi

if ! compgen -G "${SCRIPT_ROOT}/parameter/*.par" > /dev/null; then
    ACTIONS+=("No parameter/*.par files; dumps_alert_monitor.pl fails without them. Generate with:
     ${YELLOW}DUMPS_PROCESS_ROOT=${SCRIPT_ROOT} ${SCRIPTS_LINK}/update_par.sh${NC}\n")
fi

#: Create a template instance environment file if it does not exist
if [[ ! -f "${SCRIPT_ROOT}/instance/.env" ]]; then
    cat > "${SCRIPT_ROOT}/instance/.env" <<'EOF'
# Dumps instance configuration
export EMAIL_ENABLED=0
export MTA_MAIL='mtadude@cfa.harvard.edu'
export ACIS_MAIL='acisdude@cfa.harvard.edu'

# External limit files for update_par.py, pulled by scripts/sync_external.sh into external/.
# Leave EXTERNAL_SYNC_HOST empty on a host that mounts the source NFS directly.
#export EXTERNAL_SYNC_HOST='mta@<source-host>'
#export EXTERNAL_SYNC_KEY="${HOME}/.ssh/dumps_sync"
#export REMOTE_OP_LIMITS_DATABASE='/data/mta/Script/MSID_limit/op_limits.db'
#export REMOTE_ACIS_THERMAL_LIMITS='/proj/web-cxc/htdocs/acis/Thermal/MSID_Limits.txt'
#export OP_LIMITS_DATABASE="${DUMPS_PROCESS_ROOT}/external/op_limits.db"
#export ACIS_THERMAL_LIMITS="${DUMPS_PROCESS_ROOT}/external/MSID_Limits.txt"
EOF
    ACTIONS+=("Created template instance/.env with EMAIL_ENABLED=0, so no alert emails are sent.
   For production, ${YELLOW}set EMAIL_ENABLED=1${NC} in ${SCRIPT_ROOT}/instance/.env
   ${RED}Do not${NC} copy a production .env into a test installation.\n")
fi

if ! grep -q "OP_LIMITS_DATABASE" "${SCRIPT_ROOT}/instance/.env"; then
    ACTIONS+=("instance/.env has no external limit file settings. If this host does not mount the source NFS,
   add EXTERNAL_SYNC_HOST, OP_LIMITS_DATABASE and ACIS_THERMAL_LIMITS (see README: External limit files).\n")
fi

echo -e "${GREEN}Installation complete.${NC} Version ${VERSION}+${BUILD}"
echo "Active release: ${RELEASE_DIR}"

if (( ${#ACTIONS[@]} > 0 )); then
    echo
    echo -e "${YELLOW}=================================================================${NC}"
    echo -e "${YELLOW}ACTION REQUIRED (${#ACTIONS[@]})${NC}  ${SCRIPT_ROOT}"
    echo -e "${YELLOW}=================================================================${NC}"
    for i in "${!ACTIONS[@]}"; do
        echo -e "$((i + 1)). ${ACTIONS[$i]}"
    done
fi
echo
