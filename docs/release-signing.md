# PurviewInternals release signing

The manually dispatched **Sign PurviewInternals release candidate** workflow stages
the module from the exact dispatched commit on protected `main` in
`MSCloudInternals/PurviewInternals`. It signs the staged files on Windows with
SHA-256 and Microsoft's RFC 3161 timestamp service. The verification step
requires every staged PowerShell file to have a valid embedded Authenticode
signature, the configured full certificate subject and certificate profile EKU,
and a timestamp.
The signature policy covers `.ps1`, `.psm1`, `.psd1`, `.ps1xml`, `.cdxml`,
and `.xaml`. The artifact includes the tracked files under `PurviewInternals/` and
the repository license as `LICENSE.txt`. It also includes the surface registry
and fallback spec candidates from `build/metadata/` in the module's `metadata/` directory. Staging and pre-upload verification
both check that the license and JSON bytes match the blobs at the dispatched commit.
[PowerShell signing formats](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_signing?view=powershell-7.6)
and [Microsoft certificate and timestamp guidance](https://learn.microsoft.com/en-us/azure/artifact-signing/concept-certificate-management).

## Operator setup

1. Approve an existing Azure Artifact Signing account, regional endpoint, and
   active Public Trust certificate profile for PurviewInternals. Obtain the exact
   Windows certificate `Subject` from an independently trusted record of the
   approved publisher, along with the profile-specific Extended Key Usage
   (EKU) OID. Both values persist across leaf certificate renewal.
2. Configure the GitHub environment `artifact-signing` to allow only the
   branch `main`, with designated required reviewers and prevention of
   self-review. Disable bypass of the environment's protection rules. Read
   back all protections before adding federation or granting signing access.
   GitHub's current plan for the private repo does not support required
   environment reviewers. Keep signing disabled until the required controls
   are available. Set these nonsecret environment variables after verification.

   | Variable | Value |
   | --- | --- |
   | `PURVIEW_SIGNING_CLIENT_ID` | Dedicated Entra application client ID |
   | `PURVIEW_SIGNING_TENANT_ID` | Entra tenant ID |
   | `PURVIEW_SIGNING_SUBSCRIPTION_ID` | Subscription containing the approved signing account |
   | `PURVIEW_SIGNING_ENDPOINT` | Approved account's regional HTTPS signing endpoint |
   | `PURVIEW_SIGNING_ACCOUNT` | Approved signing account name |
   | `PURVIEW_SIGNING_PROFILE` | Approved Public Trust certificate profile name |
   | `PURVIEW_SIGNING_PROFILE_EKU` | Approved certificate profile's unique EKU OID |
   | `PURVIEW_SIGNING_SUBJECT` | Full approved publisher certificate subject as returned by Windows |

3. Configure federation for the dedicated application's service principal.
   The repository currently uses GitHub's default name-based OIDC subject.

   | Claim | Value |
   | --- | --- |
   | Issuer | `https://token.actions.githubusercontent.com` |
   | Subject | `repo:MSCloudInternals/PurviewInternals:environment:artifact-signing` |
   | Audience | `api://AzureADTokenExchange` |

   Read back the repository's OIDC subject configuration before applying
   federation. The environment deployment branch policy restricts the ref
   because the subject identifies the environment. [Microsoft OIDC setup](https://github.com/Azure/artifact-signing-action/blob/main/docs/OIDC.md).
4. Grant the dedicated service principal **Artifact Signing Certificate Profile
   Signer** (`2837e146-70d7-4cfd-ad55-7efa6464f958`) on the approved profile
   resource only. The scope is
   `/subscriptions/<subscription-id>/resourceGroups/<resource-group>/providers/Microsoft.CodeSigning/codeSigningAccounts/<account>/certificateProfiles/<profile>`.
   Authentication uses the federated Azure CLI session.
   [Microsoft profile-level role assignment](https://learn.microsoft.com/en-us/azure/artifact-signing/tutorial-assign-roles).

## First signing control

Confirm that GitHub reports `main` as protected. After setup and explicit
approval to create production signatures, dispatch once from `main` and
approve the environment deployment. There are no inputs.

```sh
gh workflow run sign-release.yml --repo MSCloudInternals/PurviewInternals --ref main
```

A successful run retains `PurviewInternals-signed-<commit>-<attempt>` as a
14-day Actions artifact. Download and extract it, then use PowerShell 7.6 or later on Windows to independently verify the extracted module against the approved
release commit and publisher subject. The stage check compares the file inventory
and Git blob bytes, allowing the Windows signature trailer on PowerShell scripts,
modules, manifests, and format XML. The signature check validates the embedded
signature, publisher, profile EKU, and timestamp. The import smoke test loads the
extracted module in a clean PowerShell process and checks its packaged discovery metadata.

```powershell
# Use a checkout of the release commit and set Destination to the extracted root.
./build/Stage-PurviewRelease.ps1 -Commit '<release commit SHA>' -Destination '<extracted-root>' -VerifyOnly
./build/Confirm-PurviewReleaseSignature.ps1 -ModulePath '<extracted-root>/PurviewInternals' `
    -ExpectedSubject '<full approved subject>' -ExpectedProfileEku '<approved profile EKU OID>'
pwsh -NoProfile -NonInteractive -File ./build/Test-PurviewReleaseImport.ps1 -ModulePath '<extracted-root>/PurviewInternals'
```

PowerShell Gallery publication remains deferred. The workflow retains an Actions
artifact for release review and does not create a GitHub release or publish a package.

## Build and check a Gallery package locally

Use the verified, extracted release artifact from the same commit as the checkout.
The source module directory alone lacks the discovery metadata and license.
Run from a PowerShell 7.6 or later console with PSResourceGet and `Compress-PSResource` available.

```powershell
$commit = git rev-parse HEAD
./build/New-PurviewReleasePackage.ps1 -Commit $commit -Stage ./extracted -Destination ./packages
```

The command verifies the stage against Git, compresses it, restores it from a temporary
local repository, checks the restored files byte for byte, and tests discovery in a
clean process. It removes the temporary repository registration and leaves a verified
`.nupkg` in the destination on success. It refuses to overwrite an existing package.
This check accepts unsigned development stages too. For distribution, verify the
signatures as described above before packaging. Nothing is published by this command.
