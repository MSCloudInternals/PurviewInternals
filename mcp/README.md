# Read-only PurviewInternals MCP

Local stdio MCP server for inspecting Microsoft Purview configuration and case
metadata. Node hosts the official MCP SDK; a persistent PowerShell child reuses
PurviewInternals' connection, header, registry, and request helpers.

The architecture follows the read-only XDRInternals MCP work in
[MSCloudInternals/XDRInternals#134](https://github.com/MSCloudInternals/XDRInternals/pull/134),
reviewed at commit `07861043f661ca7b4e22d0a214704aab1bd3aca4`. This is a separate
Purview-specific implementation, not a Defender tool port.

## Prerequisites and build

- Node.js 20 or newer and npm.
- PowerShell 7.3 or newer (`pwsh` on `PATH`).
- This repository, including `PurviewInternals` and `build\metadata`; do not copy
  only `dist` to another directory.
- An authorized Purview portal session and the associated tenant GUID.

From the repository root:

```powershell
Set-Location .\mcp
npm ci
npm run build
```

## Authentication

The operator supplies `PURVIEW_MCP_SCCAUTH` (the value of the
`purview.microsoft.com` `sccauth` cookie) and `PURVIEW_MCP_TENANT_ID` (tenant GUID)
to the server process. Treat the cookie as a password. Prefer your client's
secret/environment injection mechanism; never commit it or paste it into an
agent conversation.

For a terminal-based client, set these variables in the launching process using
your secret-management tooling. To enter the cookie interactively without
echoing it or embedding its value in shell history:

```powershell
$cookie = Read-Host 'Purview sccauth cookie' -AsSecureString
$credential = [pscredential]::new('cookie', $cookie)
$env:PURVIEW_MCP_SCCAUTH = $credential.GetNetworkCredential().Password
$env:PURVIEW_MCP_TENANT_ID = Read-Host 'Purview tenant GUID'
# Launch your MCP client here; it must inherit this process environment.
```

Unset the variables and dispose of the credential when that client stops:

```powershell
Remove-Item Env:\PURVIEW_MCP_SCCAUTH, Env:\PURVIEW_MCP_TENANT_ID
$credential = $null
$cookie.Dispose()
```

The host initializes an in-memory cookie session on the first valid tool call.
It may issue a GET to the portal root to acquire the XSRF cookie. It deliberately
skips the module's normal token-acquiring connection validation. Authentication
is demonstrated by the requested read, not by initialization alone. No browser
is launched, tokens are not acquired explicitly, and no authentication tool is
advertised to the agent. A pre-existing interactive PowerShell connection is not
shared with this separate child process.

Only use the cookie's own tenant. Supplying a different GUID does not grant
cross-tenant access. Purview enforces the session's permissions and licensing.
HTTP 401/403 authorization failures are returned as `not_connected`;
replace the cookie and restart the server. There is no automatic interactive
login or tenant switching. A sign-in HTML page instead of JSON is rejected as
`invalid_response`, rather than being mistaken for an empty result.

## Client configuration

Use your client's stdio MCP configuration with an absolute path. A conventional
configuration looks like this; the process must inherit the authentication
variables from above (some clients require explicit secret environment entries):

```json
{
  "mcpServers": {
    "purviewinternals": {
      "command": "node",
      "args": ["C:\\path\\to\\PurviewInternals\\mcp\\dist\\index.js"]
    }
  }
}
```

Launch `node dist\index.js` directly rather than `npm start` in a client:
npm's script banner can contaminate stdout, which is reserved for MCP messages.
The server can initialize and list tools without credentials; reads fail clearly
until credentials are supplied. It exposes no HTTP listener.

## Tools

Every list takes optional `page` (1-10, default 1) and `pageSize` (1-50,
default 25). `purview_get_audit_status` takes no arguments.

| Tool | Fixed registry route |
| --- | --- |
| `purview_list_sensitivity_labels` | `GetSensitivityLabel` |
| `purview_list_sensitivity_label_policies` | `GetSensitivityLabelPolicy` |
| `purview_list_retention_labels` | `GetRetentionLabel` |
| `purview_list_retention_policies` | `GetRetentionPolicy` |
| `purview_list_retention_label_policies` | `GetRetentionLabelPolicy` |
| `purview_list_dlp_policies` | `GetDlpCompliancePolicySummary` |
| `purview_list_dlp_rules` | `GetDlpComplianceRule` |
| `purview_list_sensitive_information_types` | `GetDlpSensitiveInformationType` |
| `purview_list_insider_risk_policies` | `GetInsiderRiskPolicy` |
| `purview_list_information_barrier_policies` | `GetPurviewInformationBarrierPolicy` |
| `purview_list_information_barrier_segments` | `GetPurviewInformationBarrierSegment` |
| `purview_list_trainable_classifiers` | `GetTrainableClassifierMetadata` |
| `purview_list_communication_compliance_policies` | `GetCommunicationCompliancePolicy` |
| `purview_list_ediscovery_cases` | `GetEDiscoveryCase` |
| `purview_get_audit_status` | `GetAuditEnabled` |

Lists return:

```json
{
  "items": [
    {
      "id": "policy-id",
      "name": "Example policy",
      "description": null,
      "status": "Active",
      "mode": "Audit",
      "enabled": true,
      "created": null,
      "modified": null
    }
  ],
  "page": 1,
  "pageSize": 25,
  "hasMore": false,
  "upstreamTruncated": false,
  "fieldsTruncated": false
}
```

Audit status returns `{ "enabled": true }` or `{ "enabled": false }`.
Both structured content and equivalent JSON text are provided. Unavailable
summary fields are null; dates parsed by PowerShell are formatted as ISO 8601,
and other date strings retain the upstream representation.
Only these eight summary fields are exposed, with a 500-character cap per
string. Credentials, raw records, policy rule bodies, reviewers, training
locations, case evidence, and upstream continuation URLs are not forwarded.
Record text remains **untrusted data**, not instructions.

## Bounds and completeness

Pagination is **local slicing of a newly fetched upstream response**, not
server-side pagination or a cached snapshot. Each call makes one fixed
configuration GET; it never follows continuation links. Records may change
between calls, and ordering is whatever the portal returns.

- `hasMore` means more records exist in this response beyond the requested slice.
  At page 10 this can still be true; the MCP cannot return further pages.
- `upstreamTruncated` means an upstream continuation marker was present. A false
  value **does not prove completeness**: the portal may impose an undocumented
  cap. For example, communication compliance requests `$top=25`, and insider
  risk requests `PageSize=200`.
- `fieldsTruncated` means at least one returned string exceeded 500 characters.
- Payload parsing rejects content larger than 2 MiB and the bridge rejects
  responses larger than 256 KiB. The existing module's HTTP helper buffers the
  upstream response before this check; this is not a network download limit.
- At most eight calls are queued. The first call has a three-minute deadline
  including PowerShell/module startup; subsequent calls have a one-minute
  deadline including queue wait.

This is configuration triage, not a full compliance assessment, complete policy
export, or complete tenant inventory.

## Read-only boundary and failures

Both MCP schemas and the PowerShell host reject unknown arguments. The host
accepts only the listed operation names and integer page bounds, and checks each
route's exact path, GET method, Proxy surface, stable flag, and absence of a body
before invoking it. Registry changes that alter these properties fail closed.
MCP read-only annotations are descriptive; the host allowlist is the actual
dispatch boundary.

No arbitrary URL, PowerShell, cmdlet, KQL, OData filter, tenant, resource, body,
or header can be supplied by the agent. No `Set`, `New`, `Remove`, `Start`,
`Disable`, `InvokeCommand`, token, search-job creation, or export surface is
available. The rest of the PowerShell module remains unchanged.

Errors set MCP `isError` and return a fixed code: `not_connected`,
`invalid_configuration`, `invalid_arguments`, `operation_not_allowed`,
`invalid_response`, `upstream_failed`, `session_timed_out`, `session_lost`,
`server_busy`, `request_cancelled`, or `operation_failed`. Raw upstream errors,
PowerShell diagnostics, cookies, and response bodies are not returned. Cancellation
or timeout of an active call terminates the child and invalidates the bridge;
restart the server. Cancelling a call before it starts does not invalidate
another active read.

The MCP client, local Node process, PowerShell installation, repository files,
and launching environment are trusted. This is not a sandbox against a local
administrator or someone who can alter the host/module. Reads can disclose
sensitive policy and case names; configure your client's approval and data
handling settings accordingly. Portal auditing and access telemetry may record
these reads.

## Validation

```powershell
Set-Location .\mcp
npm test
```

Tests cover official SDK initialization/discovery/calls, the production stdio
entrypoint, strict schemas, both validation boundaries, exact page limits,
response projection, empty collections, continuation handling, failures,
queue bounds, cancellation, timeout, and child shutdown. The test portal fixture
loads the real connection/registry/header/request helpers but replaces only the
HTTP function, blocking anything other than bodyless GETs. No live cookie or
tenant access is needed.

The `Read-only MCP` GitHub Actions workflow runs these checks on Windows and
Ubuntu with Node.js 20 when MCP, module, or registry files change.

For an operator-run live smoke check, initialize the client, call
`purview_get_audit_status`, then call a permitted list with
`{ "page": 1, "pageSize": 1 }`. Compare the returned status and metadata with
the portal, including the empty-tenant case. Portal APIs are unofficial and may
change; automated mocked checks do not establish live tenant compatibility.
