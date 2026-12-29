import runpy
import subprocess
from pathlib import Path
from unittest import TestCase, main
from unittest.mock import patch

selector = runpy.run_path(str(Path(__file__).with_name("offline-inputs.py")))
select = selector["select"]
select_diff = selector["select_diff"]
ALL = set(selector["INPUTS"])


class SelectionTests(TestCase):
    def test_documentation(self):
        self.assertEqual(select(["docs/guide.md", "docs/images/logo.webp", "mcp/README.md",
                                 "TODO.md", ".gitignore", "build/notes.md"]), set())
        self.assertEqual(select(["README.md", "docs/images/logo.webp"]), {"readme"})

    def test_suite_inputs(self):
        for path in ["tests/functions/X.Tests.ps1", "tests/assets/fixture.cs"]:
            self.assertEqual(select([path]), {"offline"}, path)
        self.assertEqual(select(["tests/node/capture.test.js"]), {"browser"})
        self.assertEqual(select(["build/Confirm-PurviewReleaseSignature.ps1"]), {"offline", "signature"})
        self.assertEqual(select(["build/metadata/purview-surface-registry.json"]),
                         {"offline", "signature", "browser", "mcp"})

    def test_mcp_inputs(self):
        for path in ["mcp/bridge/Connection.ps1", "mcp/bridge/Operations.ps1"]:
            self.assertEqual(select([path]), {"offline", "mcp"}, path)
        for path in ["mcp/package-lock.json", "mcp/src/bridge.ts", "mcp/tests/host-fixture.mjs",
                     "mcp/tests/fixtures/module-inputs.json", ".github/workflows/mcp.yml"]:
            self.assertEqual(select([path]), {"mcp"}, path)

    def test_staged_module_inputs(self):
        staged = selector["FIXTURE"]
        self.assertEqual(len(staged), len({Path(path).name.lower() for path in staged}))
        for path in [*staged, "PurviewInternals/PurviewInternals.psm1",
                     "PurviewInternals/functions/nested/New.ps1"]:
            self.assertEqual(select([path]), {"readme", "offline", "signature", "mcp"}, path)
        for path in ["PurviewInternals/functions/Set-PurviewConnectionSettings.ps1",
                     "PurviewInternals/internal/functions/PolicyReport.ps1"]:
            self.assertEqual(select([path]), {"readme", "offline", "signature"}, path)

    def test_ci_and_unknown_inputs(self):
        for path in [*selector["WORKFLOW"], "new-build-tool", "tests/new-suite/input.json"]:
            self.assertEqual(select(["docs/guide.md", path]), ALL, path)
        for path in [".github/workflows/sign-release.yml", ".github/workflows/publish-gallery.yml"]:
            self.assertEqual(select([path]), {"offline", "signature"}, path)

    def test_uncertain_diff_and_manual_dispatch(self):
        for base in ["", "0" * 40, "bad-ref"]:
            self.assertEqual(select_diff(base), ALL)
        with patch("subprocess.check_output", side_effect=subprocess.CalledProcessError(1, "git")):
            self.assertEqual(select_diff("1" * 40), ALL)
        for diff in [b"", b"docs/partial.md"]:
            with patch("subprocess.check_output", return_value=diff):
                self.assertEqual(select_diff("1" * 40), ALL)

    def test_rename_and_large_diff(self):
        changed = (b"docs/a file.md\0" * 301 + b"PurviewInternals/internal/functions/ComplianceAdmin.ps1\0"
                   b"docs/archived\nscript.md\0")
        with patch("subprocess.check_output", return_value=changed) as git:
            self.assertEqual(select_diff("1" * 40), {"readme", "offline", "signature", "mcp"})
            git.assert_called_once_with(["git", "diff", "--no-renames", "--name-only", "-z", "1" * 40, "HEAD", "--"])

    def test_alert_check_and_release_metadata(self):
        for path in ["build/check-dlp-alert-empty.js", "tests/node/fixtures/dlp-alert-empty.json"]:
            self.assertEqual(select([path]), {"browser"}, path)
        self.assertEqual(select(["build/metadata/purview-spec-candidates.json"]), {"offline", "signature"})

    def test_mixed_and_deleted_inputs(self):
        # --no-renames reports the old path even when a script moves out of the module.
        self.assertEqual(select(["PurviewInternals/functions/Test.ps1", "docs/archive.md"]),
                         {"readme", "offline", "signature"})
        self.assertEqual(select(["README.md", "tests/playwright/check.spec.js"]), {"readme", "browser"})


if __name__ == "__main__":
    main()
