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
PRIMARY_DIR="/data/mta/Script/Dumps"
SECONDARY_DIR="/data/mta4/Script/Dumps"

usage() {
    cat <<EOF
MTA Dumps Parsing Installer
Version: ${VERSION}
Usage:
    $0 <install_path>
    $0 {primary|secondary}

Arguments:
    primary     Install to primary directory /data/mta/Script/Dumps
    secondary   Install to secondary directory /data/mta4/Script/Dumps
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
#:   <SCRIPT_ROOT>/{state,parameter,data,tracelog,reports,instance}/   shared by all releases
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

#: Determine if the processing state files are present, and if not, warn the installer and suggest copiable locations.
check_state_file() {
    local state_file="$1"
    local target="${SCRIPT_ROOT}/scripts/state/${state_file}"

    if [[ ! -f "$target" ]]; then
        #: Missing state file. Recommend copying.
        echo
        echo -e "${YELLOW}=================================================================${NC}"
        echo -e "${YELLOW}STATE FILE REQUIRED${NC}"
        echo -e "${YELLOW}=================================================================${NC}"
        echo
        echo "Missing state file:"
        echo "    ${target}"
        echo
        echo "State files keep track of which Dump/tracelog files have been processed by this software to avoid repetition."
        echo "Check primary and secondary locations of Dumps processing for file copies."
        echo "PRIMARY_DIR=${PRIMARY_DIR}"
        echo "SECONDARY_DIR=${SECONDARY_DIR}"
        echo "and copy to your installed location."
        echo
    fi
}

check_state_file "processed_dumps.json"
check_state_file "processed_tracelogs.json"

#: Create a template instance environment file if it does not exist
if [[ ! -f "${SCRIPT_ROOT}/instance/.env" ]]; then
    mkdir -p "${SCRIPT_ROOT}/instance"

    cat > "${SCRIPT_ROOT}/instance/.env" <<'EOF'
# Dumps instance configuration
export EMAIL_ENABLED=0
export MTA_MAIL='mtadude@cfa.harvard.edu'
export ACIS_MAIL='acisdude@cfa.harvard.edu'
EOF
    echo -e "${YELLOW}=================================================================${NC}"
    echo -e "${YELLOW}MANUAL CONFIGURATION REQUIRED${NC}"
    echo -e "${YELLOW}=================================================================${NC}"
    echo "Created template configuration:"
    echo "    ${SCRIPT_ROOT}/instance/.env"
    echo
    echo "This installation requires an instance-specific configuration file:"
    echo
    echo "    ${SCRIPT_ROOT}/instance/.env"
    echo
    echo "For production, go to the create template file and define:"
    echo
    echo "    export EMAIL_ENABLED=1"
    echo "    export MTA_MAIL='mtadude@cfa.harvard.edu'"
    echo "    export ACIS_MAIL='acisdude@cfa.harvard.edu'"
    echo
    echo "Otherwise, the template configuration will be used and avoid sending alerts to production email recipients."
    echo "The Dumps monitoring scripts will NOT run unless these"
    echo "environment variables are explicitly configured."
    echo
    echo -e "${RED}WARNING:${NC} Copying a production .env file into a test"
    echo "installation may cause alerts to be sent to production"
    echo "email recipients."
    echo
fi


echo "${VERSION}+${BUILD}" > "${SCRIPT_ROOT}/.version"

echo
echo -e "${GREEN}Installation complete.${NC}"
echo "Version: ${VERSION}+${BUILD}"
echo