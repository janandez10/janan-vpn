#!/usr/bin/env python3
"""Used by .github/workflows/build.yml right after a release is published: writes the
new version/build-code/download-url into config/servers.json's "update" field, so every
installed app's checkRemote() sees the new release and can offer (or download) it.

Usage: set_update_pointer.py <run_number> <asset_download_url>
"""
import json
import sys


def main() -> None:
    if len(sys.argv) != 3:
        print("usage: set_update_pointer.py <run_number> <asset_download_url>", file=sys.stderr)
        raise SystemExit(2)
    run, url = sys.argv[1], sys.argv[2]
    path = "config/servers.json"
    with open(path) as f:
        data = json.load(f)
    data["update"] = {"version": f"1.0.{run}", "code": int(run), "url": url}
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
