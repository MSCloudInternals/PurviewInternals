import runpy
from pathlib import Path
from unittest import TestCase, main

select = runpy.run_path(str(Path(__file__).with_name("offline-inputs.py")))["select"]


class SelectionTests(TestCase):
    def test_documentation(self):
        self.assertEqual(select(["docs/guide.md", "docs/images/logo.webp", "mcp/README.md",
                                 "TODO.md", ".gitignore", "build/notes.md"]), set())
        self.assertEqual(select(["README.md", "docs/images/logo.webp"]), {"readme"})

    def test_suite_inputs(self):
        for path in ["tests/functions/X.Tests.ps1", "tests/assets/fixture.cs",
                     "mcp/bridge/Connection.ps1", "mcp/bridge/Operations.ps1"]:
            self.assertEqual(select([path]), {"offline"}, path)
        self.assertEqual(select(["tests/node/capture.test.js"]), {"browser"})
        self.assertEqual(select(["build/Confirm-PurviewReleaseSignature.ps1"]), {"offline", "signature"})
        self.assertEqual(select(["build/metadata/purview-surface-registry.json"]),
                         {"offline", "signature", "browser"})

    def test_alert_check_and_release_metadata(self):
        for path in ["build/check-dlp-alert-empty.js", "tests/node/fixtures/dlp-alert-empty.json"]:
            self.assertEqual(select([path]), {"browser"}, path)
        self.assertEqual(select(["build/metadata/purview-spec-candidates.json"]), {"offline", "signature"})
        self.assertEqual(select(["build/metadata/other.json"]), set())

    def test_mixed_and_deleted_inputs(self):
        # --no-renames reports the old path even when a script moves out of the module.
        self.assertEqual(select(["PurviewInternals/functions/Test.ps1", "docs/archive.md"]),
                         {"readme", "offline", "signature"})
        self.assertEqual(select(["README.md", "tests/playwright/check.spec.js"]), {"readme", "browser"})


if __name__ == "__main__":
    main()
