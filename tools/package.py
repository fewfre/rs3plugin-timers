"""Build the zip to upload to mod.io: only what the client loads.

Usage (from anywhere in the repo):
    python -I tools/package.py

Writes dist/persistent-timers-<version>.zip (version from plugin.json), with
plugin.json, main.lua, LICENSE, and src/ at the zip's root, as PrettyUI's own
mod.io zip has them. Specs, tools, types, and docs stay out.

Only files git tracks go in, and it refuses while any of them has uncommitted
changes (edits through the dev_plugins junction are live), so the zip matches
the commit to tag.
"""

import json
import os
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATHS = ["plugin.json", "main.lua", "LICENSE", "src"]


def git(*args):
    return subprocess.run(
        ["git", *args], cwd=ROOT, check=True, capture_output=True, text=True
    ).stdout


def main():
    changed = git("status", "--porcelain", "--untracked-files=all", "--", *PATHS)
    if changed.strip():
        print("Commit or stash these first:\n" + changed, file=sys.stderr)
        return 1
    names = sorted(git("ls-files", "--", *PATHS).splitlines())
    with open(os.path.join(ROOT, "plugin.json"), encoding="utf-8") as f:
        version = json.load(f)["version"]
    out = os.path.join(ROOT, "dist", f"persistent-timers-{version}.zip")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name in names:
            z.write(os.path.join(ROOT, name), name)
    print(f"{out}: {len(names)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
