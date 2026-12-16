# Dumps Parsing

This repository handles the parsing of dumps files into tracelog intermediary file for downstream resources
as well as running a Dumps_mon monitoring perl apparatus to send notifications of abnormal MSID behavior.

## Dependencies

The following dependencies must be accessible for the Dumps processing software to run properly:
- GOT Dumps file archive file directory
- A Ska3 Conda environment with Perl: (This doesn't have to be the flight installation. WE can create a copy of this environment)
- Data systems software: (Specifically the acorn tool)
- A file copy of the MTA op_limits.db limit database (for the update_par.py script updating alert parameters)
- A file copy of the ACIS MSID_Limits.txt limit database (for the update_par.py script updating alert parameters)
- A file copy of the Snapshot .scs107alert marker file (used in a small subsection of the Dumps alert monitor). Currently that subsection is never reached; see [known_issues.md](known_issues.md).
- A local mail sever with the ability to email the mtadude@cfa.harvard.edu and acisdude@cfa.harvard.edu distribution lists.

## Scripts

- install.sh: Installs the MTA Dumps processing software and dependencies into a preconfigured primary or secondary location or a specified file path.
    
    Installation must also include configuring the instance/.env environment file with the appropriate environment variables for the instance, such as enabling emails, and specifying the MTA, ACIS email addresses for sending notifications.

    Each install copies the code into `releases/<X.Y.Z>/`, using the full version from `version.conf`, and points the `scripts` symlink at that release's `scripts/` directory. Reinstalling a version that is already present refreshes it in place. Older releases are kept: after each install, check the installed location and decide whether to manually remove releases that are no longer needed. To roll back, point the symlink at an older release:

    ```
    ln -sfn releases/<X.Y.Z>/scripts ${DUMPS_PROCESS_ROOT}/scripts
    ```

    The installer stops without changing anything if it finds an installation whose `scripts/` is a real directory (the layout before releases), and prints the steps to move `scripts/state` and `scripts/parameter` up to the root.
- init_processed_dumps.py: Creates `state/processed_dumps.json` for a new installation, recording every Dump file currently in the source directory as processed.

### Processing Scripts

The following scripts require the definition of the environment variable `DUMPS_PROCESS_ROOT` to point to the root directory of the Dumps processing software.
If this variable is not defined by the running wrapper script, then it will determine the root directory by the location of the script itself. These scripts must be run on a system which can view the DSOPS GOT directory and have access to the dumps files (c3po-v, r2d2-v, colossus-v).

- parse_dumps.sh: Parses dumps files into tracelog intermediary files for downstream resources.
    - parse_dump_files.py: Python script for unzipping the Dumps files and running acorn to parse data into tracelog intermediary files.
- dumps_alert_monitor.sh: Runs the Dumps alert monitor perl script to send notifications of abnormal MSID behavior.
    - dumps_alert_monitor.pl: Perl script for Dumps alert monitoring the tracelog intermediary files and sending notifications of abnormal MSID behavior.
    - cleanup_tracelog.py: Cleans up the tracelog intermediary files that are older than 10 days.
- update_par.sh: Sources `instance/.env`, then runs update_par.py.
    - update_par.py: Updates the parameters used in Dumps alerts from op_limits.db and MSID_Limits.txt. Their paths are read from `OP_LIMITS_DATABASE` and `ACIS_THERMAL_LIMITS`, defaulting to the HEAD NFS locations.
- sync_external.sh: Pulls current copies of op_limits.db and MSID_Limits.txt into `external/`. See [External limit files](#external-limit-files).

## Notable Directories

- DUMPS_PROCESS_ROOT: Application software root. All files for this task live under this directory.
    - scripts/: symlink to `releases/<X.Y.Z>/scripts`, the active release's executable source code and library modules.
    - scripts/resource: software resource library. Template text files and MSID list for the acorn processing of a dump file. Versioned with each release.
    - releases/: one directory per installed version, each with its own `scripts/`, README and `.version` file.
    - state/: installation-specific directory to keep software state information of which dump and tracelog files have been processed. Shared by all releases.
    - parameter/: periodically updated parameter files used by the dumps_alert_monitor.pl. Shared by all releases.
    - data: Intermediary directory for unzipped Dump Files ready for acorn processing
    - tracelog: Tracelog files form Acorn processed dump files
    - instance: installation-specific directory for configuration files
    - external: local copies of op_limits.db and MSID_Limits.txt, kept current by sync_external.sh
    - reports: Intermediary directory for Dumps alert monitor reports and lock files.

## Crontab mta@bb8

```
DUMPS_PROCESS_ROOT=/data/mta/Script/Dumps

32 */3 * * * ${ENV_FLIGHT}/bin/skare ${DUMPS_PROCESS_ROOT}/scripts/parse_dumps.sh >> ${HOME}/Logs/parse_dumps.cron 2>&1
35 1 1 * * ${ENV_FLIGHT}/bin/skare ${DUMPS_PROCESS_ROOT}/scripts/update_par.sh >> ${HOME}/Logs/update_dumps_mon_par.cron 2>&1
40 */3 * * *  ${ENV_FLIGHT}/bin/skare ${DUMPS_PROCESS_ROOT}/scripts/dumps_alert_monitor.sh >> ${HOME}/Logs/dumps_alert_mon.cron 2>&1
15 */6 * * * ${DUMPS_PROCESS_ROOT}/scripts/sync_external.sh >> ${HOME}/Logs/dumps_sync_external.cron 2>&1
```

## External limit files

update_par.py needs op_limits.db and MSID_Limits.txt, which live on the HEAD NFS. A host that does not mount that NFS keeps local copies in `${DUMPS_PROCESS_ROOT}/external/`. sync_external.sh pulls those copies over rsync/ssh, and `instance/.env` points update_par.py at them.

The sync replaces each file atomically and skips unchanged files. If the sync fails it exits non-zero and leaves the previous copies in place, so update_par.py keeps working from the last good copy.

### instance/.env

```
export EXTERNAL_SYNC_HOST='mta@<source-host>'          # empty: copy from the local filesystem
export EXTERNAL_SYNC_KEY="${HOME}/.ssh/dumps_sync"     # optional, this is the default
export REMOTE_OP_LIMITS_DATABASE='/data/mta/Script/MSID_limit/op_limits.db'              # optional, default
export REMOTE_ACIS_THERMAL_LIMITS='/proj/web-cxc/htdocs/acis/Thermal/MSID_Limits.txt'    # optional, default
export OP_LIMITS_DATABASE="${DUMPS_PROCESS_ROOT}/external/op_limits.db"
export ACIS_THERMAL_LIMITS="${DUMPS_PROCESS_ROOT}/external/MSID_Limits.txt"
```

### One-time SSH key setup

1. On the pipeline host, as the cron user (mta):
    ```
    ssh-keygen -t ed25519 -f ~/.ssh/dumps_sync -N '' -C 'dumps external limit sync'
    ```
2. On the source host, append `~/.ssh/dumps_sync.pub` to the cron user's `~/.ssh/authorized_keys` and restrict it:
    ```
    from="<pipeline-host>",no-pty,no-port-forwarding,no-agent-forwarding,no-X11-forwarding ssh-ed25519 AAAA... dumps external limit sync
    ```
    To limit the key further to read-only rsync, also add `command="rrsync -ro /"` (rrsync ships with rsync).
3. Test it, then run the first sync before update_par.sh is next due:
    ```
    ssh -i ~/.ssh/dumps_sync -o BatchMode=yes mta@<source-host> true
    ${DUMPS_PROCESS_ROOT}/scripts/sync_external.sh
    ```
