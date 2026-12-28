"""Select offline jobs from the full change set, including both sides of renames."""

import os
import subprocess
from fnmatch import fnmatchcase

WORKFLOW = (".github/workflows/offline-tests.yml", ".github/offline-inputs.py")
MODULE = ("PurviewInternals/*.ps1", "PurviewInternals/*.psd1", "PurviewInternals/*.psm1", "PurviewInternals/*.ps1xml")
RELEASE = ("PurviewInternals/*",
    "LICENSE", "build/metadata/purview-spec-candidates.json", "build/metadata/purview-surface-registry.json", "build/*Release*.ps1",
    "tests/general/Release*.Tests.ps1",
)
INPUTS = {
    "offline": RELEASE + (
        "tests/pester.ps1", "tests/functions/*.ps1", "tests/general/*.ps1",
        "tests/assets/*.ps1", "tests/assets/*.cs", "tests/assets/*.yml", "build/*.ps1", "mcp/bridge/Connection.ps1",
        "mcp/bridge/Operations.ps1",
    ),
    "signature": RELEASE,
    "browser": (
        ".github/offline-browser-capture/*", "build/capture-purview-browser-endpoints.js",
        "build/check-dlp-alert-empty.js", "tests/node/fixtures/*.json",
        "build/playwright.offline.config.js", "build/PurviewSurfaceRegistry.ps1",
        "build/metadata/purview-surface-registry.json", "tests/node/*.js", "tests/playwright/*.js",
    ),
    "readme": MODULE + ("README.md", "build/test-purview-read-documentation.ps1"),
}


def select(paths):
    return {
        job for job, patterns in INPUTS.items()
        if any(fnmatchcase(path, pattern) for path in paths for pattern in WORKFLOW + patterns)
    }


if __name__ == "__main__":
    # Compare the PR merge tree with its base, or the entire push with its previous tip.
    base = os.environ["BASE"]
    if base == "0" * 40:
        jobs = set(INPUTS)
    else:
        changed = subprocess.check_output(
            ["git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD", "--"]
        )
        jobs = select(os.fsdecode(changed).split("\0"))
    for job in INPUTS:
        print(f"{job}={str(job in jobs).lower()}")
