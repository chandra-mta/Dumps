#!/usr/bin/env python3

"""

**init_processed_dumps.py:** Create a fresh scripts/state/processed_dumps.json for a new installation.

Every Dump file currently in DUMPS_SOURCE_DIR is recorded as already processed,
so a new installation starts without reprocessing any existing Dump files.
Run this once at installation, on a machine that can see DUMPS_SOURCE_DIR.

Usage:
    python3 init_processed_dumps.py <install_path> [--source-dir DIR]

"""

import os
import sys
import json
import argparse
from glob import glob
from pathlib import Path

DUMPS_SOURCE_DIR = os.getenv("DUMPS_SOURCE_DIR") or "/data/wsops/GOT/input"


def main():
    parser = argparse.ArgumentParser(description="Create processed_dumps.json listing all current Dump files as processed.")
    parser.add_argument("install_path", help="Root directory of the Dumps installation")
    parser.add_argument("--source-dir", default=DUMPS_SOURCE_DIR,
                        help="Dump source directory; must match DUMPS_SOURCE_DIR used by parse_dump_files.py "
                             "(default: $DUMPS_SOURCE_DIR or /data/wsops/GOT/input)")
    args = parser.parse_args()

    source_dir = Path(args.source_dir)
    if not source_dir.is_dir():
        sys.exit(f"Source directory not found: {source_dir}")

    state_file = Path(args.install_path).resolve() / "scripts" / "state" / "processed_dumps.json"
    if state_file.exists():
        sys.exit(f"State file already exists, not overwriting: {state_file}")

    #: Same glob as parse_dump_files.py so the recorded paths match exactly
    dump_files = sorted(glob(f"{source_dir}/*Dump_EM*.gz"))

    state_file.parent.mkdir(parents=True, exist_ok=True)
    with open(str(state_file), "w") as f:
        json.dump(dump_files, f, indent=2)

    print(f"Recorded {len(dump_files)} Dump files from {source_dir} as processed in {state_file}")


if __name__ == "__main__":
    main()
