# eDiscovery README command inventory check

Track C uses PurviewInternals base `507e8baef0a16894a92cd8aa8ca51c397b80ccca`, the verified base of the prepared worktree.

| Sibling revision inspected | Relevant tooling |
| --- | --- |
| M365Internals `3ce351e7eead57463367dc21a4af4416e67592ee` | `build/PortalSurfaceRegistry.ps1` and `tests/general/PortalSurfaceRegistry.Tests.ps1` validate registry references and exercise generated plans and mappings. `build/Compare-M365AdminSpecCoverage.ps1` and its tests compare canonical spec operations with registry methods and paths and report coverage gaps by operation. |
| XDRInternals `de6b04bb28824d8f8a8a596d52ac69347c814ccb` | `build/Test-CmdletDocumentationSync.ps1` regenerates tracked documentation outputs in a temporary copy and checks their hashes. `tests/build/CmdletDocumentationSync.Verification.Tests.ps1` exercises stale output and confirms the originals are preserved. |

Purview's `tests/general/Module.Tests.ps1` checks the exported function inventory, and `tests/general/PurviewSurfaceRegistry.Tests.ps1` checks registry structure and selected routes and plans. The help assertions in `tests/functions/Get-PurviewConnection.Tests.ps1` cover connection commands. A README inventory typo can pass all of these checks. In an archived copy of the base with only the typo below, all 74 tests from `tests/general`, `Get-PurviewConnection.Tests.ps1`, and `Get-PurviewEDiscoveryCase.Tests.ps1` passed with Pester 5.7.1 on both PowerShell versions.

The pilot compares the module's `Get-PurviewEDiscovery*` function exports with standalone command bullets in the README. This one family currently has two exports and already has both a README inventory and registry coverage. The check reports names on either side of the difference, requires only PowerShell, and reads the module metadata without calling any Purview commands. Its scope is command-name presence in the inventory.

## Reproduce from the Track C worktree root

Run in Bash. The fixture changes one README bullet and leaves the original file intact.

```bash
(
  set -eu
  fixture=$(mktemp)
  trap 'rm -f "$fixture"' EXIT
  sed 's/^  - `Get-PurviewEDiscoveryCase`$/  - `Get-PurviewEDiscoveryCases`/' README.md > "$fixture"

  for pwsh_exe in /home/paseo/.local/bin/pwsh /usr/bin/pwsh; do
    "$pwsh_exe" -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
    "$pwsh_exe" -NoProfile -File ./build/test-purview-read-documentation.ps1

    status=0
    "$pwsh_exe" -NoProfile -File ./build/test-purview-read-documentation.ps1 \
      -ReadmePath "$fixture" || status=$?
    test "$status" -eq 1

    "$pwsh_exe" -NoProfile -File ./build/test-purview-read-documentation.ps1
  done
)
```

| PowerShell | Initial README | Disposable fixture | Final README |
| --- | --- | --- | --- |
| 7.6.6 | Exit 0, two matches | Exit 1, command names reported | Exit 0, two matches |
| 7.7.0 | Exit 0, two matches | Exit 1, command names reported | Exit 0, two matches |

The diagnostic identifies the missing `Get-PurviewEDiscoveryCase` entry and the stale `Get-PurviewEDiscoveryCases` entry, which has no matching export.

## Integration handoff

Add this step to each PowerShell version in the existing offline matrix, from the repository root.

```bash
"$RUNNER_TEMP/purview-pwsh/pwsh" -NoProfile -File ./build/test-purview-read-documentation.ps1
```

M365Internals could reuse the two-way inventory comparison and one-entry fixture for any manually maintained command list, alongside its operation-coverage report. XDRInternals already verifies generated files as a whole. It could reuse the command-level diff in the drift diagnostic if maintainers want to see which README inventory entries changed.
