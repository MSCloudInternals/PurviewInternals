"""Select validation from the full PR merge diff, including both sides of renames."""

import json
import os
import re
import subprocess
from fnmatch import fnmatchcase
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = (".github/workflows/offline-tests.yml", ".github/offline-inputs.py", ".github/test-offline-inputs.py")
DOCS = ("docs/*.md", "docs/images/*.webp", "build/*.md", "mcp/README.md", "mcp/.gitignore",
        "TODO.md", "CHANGELOG.md", ".gitignore")
MODULE = ("PurviewInternals/*.ps1", "PurviewInternals/*.psd1", "PurviewInternals/*.psm1", "PurviewInternals/*.ps1xml")
RELEASE = (
    "PurviewInternals/*", "LICENSE", "build/metadata/*.json", "build/*Release*.ps1",
    "tests/general/Release*.Tests.ps1", ".github/workflows/sign-release.yml", ".github/workflows/publish-gallery.yml",
)
INPUTS = {
    "offline": RELEASE + (
        "tests/pester.ps1", "tests/functions/*", "tests/general/*", "tests/assets/*",
        "build/*.ps1", "mcp/bridge/Connection.ps1", "mcp/bridge/Operations.ps1",
    ),
    "signature": RELEASE,
    "browser": (
        ".github/offline-browser-capture/*", "build/capture-purview-browser-endpoints.js",
        "build/check-dlp-alert-empty.js", "tests/node/*", "tests/playwright/*",
        "build/playwright.*.config.js", "build/PurviewSurfaceRegistry.ps1",
        "build/metadata/purview-surface-registry.json",
    ),
    "readme": MODULE + ("README.md", "build/test-purview-read-documentation.ps1"),
    "mcp": ("mcp/*", ".github/workflows/mcp.yml", "build/metadata/purview-surface-registry.json"),
}

# Only ordinary function scripts outside the staged fixture can be ruled out.
# Keep module entry points, new layouts and registry changes conservative.
FUNCTION = re.compile(r"PurviewInternals/(?:internal/)?functions/[^/]+\.ps1")
FIXTURE = json.loads((ROOT / "mcp/tests/fixtures/module-inputs.json").read_text(encoding="utf-8"))
if not isinstance(FIXTURE, list) or not FIXTURE or not all(FUNCTION.fullmatch(path) for path in FIXTURE):
    raise ValueError("Invalid MCP fixture input list")


def select(paths):
    jobs = set()
    for path in paths:
        if any(fnmatchcase(path, pattern) for pattern in DOCS):
            continue
        matched = {
            job for job, patterns in INPUTS.items()
            if any(fnmatchcase(path, pattern) for pattern in patterns)
        }
        if path in WORKFLOW or not matched:
            return set(INPUTS)
        if path.startswith("PurviewInternals/") and (not FUNCTION.fullmatch(path) or path in FIXTURE):
            matched.add("mcp")
        jobs.update(matched)
    return jobs


def select_diff(base):
    # Manual dispatch, missing history and ambiguous comparisons run everything.
    if not re.fullmatch("[0-9a-f]{40}", base) or base == "0" * 40:
        return set(INPUTS)
    try:
        changed = subprocess.check_output(
            ["git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD", "--"]
        )
    except subprocess.CalledProcessError:
        return set(INPUTS)
    if not changed.endswith(b"\0"):
        return set(INPUTS)
    return select(os.fsdecode(changed[:-1]).split("\0"))


if __name__ == "__main__":
    jobs = select_diff(os.environ.get("BASE", ""))
    for job in INPUTS:
        print(f"{job}={str(job in jobs).lower()}")
