# PurviewInternals release signing

The manually dispatched **Sign PurviewInternals release candidate** workflow stages
the module from the exact dispatched commit on protected `main` in
`MSCloudInternals/PurviewInternals`. It signs the staged files on Windows with
SHA-256 and Microsoft's RFC 3161 timestamp service. The verification step
requires every staged PowerShell file to have a valid embedded Authenticode
signature, the configured full certificate subject and certificate profile EKU,
and a timestamp.
The signature policy covers `.ps1`, `.psm1`, `.psd1`, `.ps1xml`, `.cdxml`,
and `.xaml`. The release contains three signable files and three data files
under `PurviewInternals/`.

| File | Source at the dispatched commit |
| --- | --- |
| `PurviewInternals.psm1` | Generated from the module bootstrap and function scripts |
| `PurviewInternals.psd1` | Original manifest |
| `PurviewInternals.Format.ps1xml` | Original format definitions |
| `LICENSE.txt` | Repository `LICENSE` |
| `metadata/purview-surface-registry.json` | Matching file in `build/metadata/` |
| `metadata/purview-spec-candidates.json` | Matching file in `build/metadata/` |

[PowerShell signing formats](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_signing?view=powershell-7.6)
and [Microsoft certificate and timestamp guidance](https://learn.microsoft.com/en-us/azure/artifact-signing/concept-certificate-management).

## Reproduce the unsigned release locally

Use PowerShell 7.6 or later with Git and choose a new destination outside the checkout.

```powershell
$commit = git rev-parse HEAD
$stage = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
./build/Stage-PurviewRelease.ps1 -Commit $commit -Destination $stage
./build/Stage-PurviewRelease.ps1 -Commit $commit -Destination $stage -VerifyOnly
pwsh -NoProfile -NonInteractive -File ./build/Test-PurviewReleaseImport.ps1 -ModulePath (Join-Path $stage PurviewInternals)
```

Development imports still load individual scripts. Staging checks the archived
inputs against Git blobs, keeps the Utility bootstrap and replaces the loading
loop with the source text from `internal/functions/` followed by `functions/`.
Each group uses ordinal path order. The generator retains comment-based help,
uses UTF-8 without a BOM and LF line endings, and replaces the development
metadata helper only when its complete definition matches the expected source.
Staging and verification fail if the definition changes or is missing or duplicated.

The generated helper resolves both JSON artifacts only under the module's own
`metadata/` directory. If either artifact is missing, its reader reports an error
even when a valid copy exists in a sibling `build/metadata/` directory.
Development imports retain the repository fallback.

Every `-VerifyOnly` run rebuilds the expected module in fresh temporary storage
from the specified commit, which must match HEAD. It rejects links, missing or
additional paths, and changes to unsigned payload bytes. It accepts the supported
terminal signature trailer on signable files. Only the separate Windows
Authenticode check establishes signature validity and signer identity.

## Operator setup

1. Approve an existing Azure Artifact Signing account, regional endpoint, and
   active Public Trust certificate profile for PurviewInternals. Obtain the exact
   Windows certificate `Subject` from an independently trusted record of the
   approved publisher, along with the profile-specific Extended Key Usage
   (EKU) OID. Both values persist across leaf certificate renewal.
2. Configure the GitHub environment `artifact-signing` to allow only the
   branch `main`. Require the maintainer as the sole reviewer, allow
   self-approval and disable administrator bypass. Verify these settings before
   granting signing access. Configure the following nonsecret environment variables.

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
and unsigned bytes against the regenerated module and original Git blobs,
allowing the Windows signature trailer on the module, manifest and format XML. The signature check validates the embedded
signature, publisher, profile EKU, and timestamp. The import smoke test loads the
extracted module in a clean PowerShell process and checks its packaged discovery metadata.

```powershell
# Use a checkout of the release commit and set Destination to the extracted root.
./build/Stage-PurviewRelease.ps1 -Commit '<release commit SHA>' -Destination '<extracted-root>' -VerifyOnly
./build/Confirm-PurviewReleaseSignature.ps1 -ModulePath '<extracted-root>/PurviewInternals' `
    -ExpectedSubject '<full approved subject>' -ExpectedProfileEku '<approved profile EKU OID>'
pwsh -NoProfile -NonInteractive -File ./build/Test-PurviewReleaseImport.ps1 -ModulePath '<extracted-root>/PurviewInternals'
```

The signing workflow retains an Actions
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

## Publish the verified package

Use the same package for the GitHub release and the Gallery. Keep the original
signed workflow archive and its digest. Package the verified signed stage, install
from a local feed and compare the installed files against the stage. Preserve
the exact `.nupkg` and its SHA-256. Do not package the checkout directly.

1. Configure the repository variables `GALLERY_SIGNER_SUBJECT` and
   `GALLERY_PROFILE_EKU` from the approved signing profile. The verification
   job uses these public certificate details without signing access.
2. Restrict the separate `powershell-gallery` environment to the `main` branch,
   with the maintainer as sole reviewer, self-approval allowed and administrator
   bypass disabled. Store a short-lived [Gallery API key](https://learn.microsoft.com/powershell/gallery/how-to/managing-profile/creating-apikeys)
   as the environment secret `PSGALLERY_API_KEY`. Scope it to `PurviewInternals` only.
   Choose new-package permission for the first release and a version-publishing
   permission for updates. Never put a key in dispatch inputs or a release asset.
3. Draft a GitHub release tagged `v<version>` targeting the exact signed commit.
   Attach `PurviewInternals.<version>.nupkg` and include its SHA-256 in the notes.
   Check the target and assets before publishing. Immutable releases lock the
   tag and files. The automatic GitHub source archives lack the signatures.
4. Run **Publish PurviewInternals to PowerShell Gallery** from protected `main`
   with the stable version (for example `0.1.0`) and **publish unchecked**.
   This checks the published immutable asset, attestation, digest, identity,
   signatures and timestamps without accessing the Gallery key.
5. For a real publication, run again with **publish checked**. Compare the
   verification summary with the retained digest before approving the
   `powershell-gallery` deployment. The new job downloads the same asset and
   checks the digest again before sending it to PSGallery.
6. Verify the version on the [Gallery](https://www.powershellgallery.com/packages/PurviewInternals)
   and install from PSGallery in a clean profile. Verify the publisher and
   installed files again. If publishing times out, check the listing and version
   before retrying. If you used a one-time key, revoke it and remove the
   corresponding environment secret. If you use a reusable key scoped to the
   PurviewInternals package, keep it in the protected `powershell-gallery`
   environment and rotate it before it expires.
