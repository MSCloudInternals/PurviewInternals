# Microsoft Purview portal coverage

[Roadmap and priorities](roadmap.md) · [0.1.0 source](https://github.com/MSCloudInternals/PurviewInternals/tree/v0.1.0) · [Public command inventory](../PurviewInternals/PurviewInternals.psd1) · [MCP tools](../mcp/README.md)

Reviewed 2026-12-28 against **361 exported commands** in 0.1.0. The audit job and event commands bring the total to 363 in 0.2.0. Version 0.3.0 added `Get-PurviewEndpointDlpNetworkShareGroup` for a total of **364 commands**. The 0.3.1 source keeps that count. The [DLP policy map](usage-reference.md#map-dlp-rules-to-policies), [Data Explorer aggregates](usage-reference.md#data-explorer-classification-counts) and [SharePoint locations](usage-reference.md#data-explorer-sharepoint-locations) bring the development checkout to 367 commands. The [registry](../build/metadata/purview-surface-registry.json) contains 45 discovery views (`discoveryRoutes`) and 135 routes, 132 marked stable. Those counts measure different things. A view can call several routes, and one route can serve many commands. None is a denominator for portal parity.

The tables compare documented portal tasks with the public PowerShell commands in source. Examples are representative. **Gap** means no dedicated public workflow was identified for that task. **Verify** means related data or a generic command exists and needs a closer comparison before adding anything. A read does not imply write support. Several [Admin API writes](purview-read-endpoints.md) remain preview operations.

This is a source and documentation review. It includes features that may be hidden by license, role, region, rollout or billing. It does not certify every blade in a live tenant. Links in the first column describe the Microsoft feature, not a promise that it exposes an automatable portal interface.

## Security and information protection

| Portal task | 0.3.1 source coverage | Remaining work |
| --- | --- | --- |
| [DLP alert triage](https://learn.microsoft.com/en-us/purview/dlp-alerts-dashboard-learn) | `Get-PurviewAlertPolicy`, `Get-PurviewDlpAlertInsight`, aggregation settings | **Gap.** Only the [empty Standard list](#dlp-alerts-standard-tab) was observed. Verify populated rows, detail, policy and rule correlation, assignment and status history. |
| [DLP policy evaluation](https://learn.microsoft.com/en-us/purview/dlp-learn-about-dlp) | DLP policy and rule commands, [verified rule membership](#dlp-rule-membership), [policy sync status](#dlp-policy-sync-status) in 0.2.0, [aggregate diagnostics](#aggregate-policy-inventory), [single-policy diagnostics](#expired-dlp-simulation) in 0.4.0 development, settings, email templates and workflow inventory | **Gap.** Simulation matches, distribution errors, policy tips, overrides and exception reporting. **Verify** workload-specific actions and template coverage before adding parameters. |
| [Endpoint DLP settings](https://learn.microsoft.com/en-us/purview/dlp-configure-endpoint-settings) | Combined settings, app and browser restrictions, domain lists, exclusions, printer, file extension and removable media groups, evidence and diagnostics. 0.3.0 adds a read-only [network share group inventory](usage-reference.md#endpoint-dlp-network-share-groups). The native PolicyConfig response showed an empty inventory and later one synthetic group. Neither observation establishes policy enforcement. | **Verify** network share exclusions, Bluetooth apps, file scanning limits, advanced label protection and grouped domains against the combined response. Preserve unknown group fields on edits. |
| [Device operations](https://learn.microsoft.com/en-us/purview/whats-new) | Device inventory, health, package, status history, tenant and configuration policies | **Gap.** Per-device policy deployment and onboarding failures, scan history and permission readiness. **Verify** native multi-page inventory and coverage of FTP and SFTP controls. |
| [Network Data Security](https://learn.microsoft.com/en-us/purview/dlp-network-data-security-learn) | Shared DLP policy and rule structures | **Verify** network-specific locations, browser and connected-app coverage. **Gap.** Dedicated integration health, policy evaluation and network activity reports. Keep external setup with the owning service. |
| [Sensitivity labels](https://learn.microsoft.com/en-us/purview/whats-new) | Label, publishing policy, auto-label policy and rule commands, [aggregate status](#aggregate-policy-inventory), tenant and SharePoint settings | **Gap.** Simulation results, policy insights, distribution failures and per-location publishing status. **Verify** encryption, container settings, defaults and label dependencies before edits. |
| [Classifiers](https://learn.microsoft.com/en-us/purview/data-classification-overview) | SITs, rule packages, dictionaries, EDM schemas, trainable classifiers, OCR and classification types | **Gap.** Classifier test and training status, EDM upload and indexing health, fingerprint management and usage references. **Verify** schema reads across tenants. |
| [Data Explorer](https://learn.microsoft.com/en-us/purview/data-classification-data-explorer) and [Content Explorer](https://learn.microsoft.com/en-us/purview/data-classification-content-explorer) | `Get-PurviewDataExplorerLocation` reads SharePoint root counts. `Get-PurviewDataExplorerAggregate` reads counts, optional workload breakdowns and snapshots for one type. `Get-PurviewDataSecurityOverview` reads Home aggregates. `Get-PurviewMipSavedQuery` reads saved queries. | **Partial.** The [Data Explorer comparison](#data-explorer-aggregates) verified selected counts in the portal. The module matched 62 ID and count pairs in a separate lab check. [SharePoint root locations](#data-explorer-sharepoint-locations) have two lab comparisons. Deeper paths, bounded item metadata and saved-query execution remain gaps. Treat list and content privileges separately. |
| [Activity Explorer](https://learn.microsoft.com/en-us/purview/data-classification-activity-explorer) | [Activity Explorer paging](#activity-explorer-paging) confirmed continuation and a terminal page. In 0.2.0, [bounded reports](usage-reference.md#activity-explorer-paging) distinguish a page limit from the end of continuation and count repeated and missing identities. | Workload totals matched one portal window. Verify activity labels and additional filter combinations. |
| [Information barriers](https://learn.microsoft.com/en-us/purview/whats-new) | Segments, policies, policy applications and analytics settings | **Gap.** Compliance report status, scoped results, failed applications and impacted resources. Keep report generation separate from retrieval. |

### Aggregate policy inventory

Both live inventory responses supplied the exact string `"Success"` in the envelope’s `ResultCode` and omitted `ResultCode` on individual rows. A sanitized inventory sample showed `LastPage = true`, exact record counts and `TotalResultCount = -1` for both reads. Each policy had a distinct GUID equal to its Exchange object ID, and matching string `Identity` and `Id` values.

- Both [auto-label policies](usage-reference.md#auto-sensitivity-labeling) reported `TestWithoutNotifications`, enabled true, sync `Unknown` and distribution `Pending`. All five counters were zero. Test status, verdict, last simulation completion date and version were null.
- All nine [DLP policies](usage-reference.md#check-dlp-policy-diagnostics) reported sync `Success`, distribution `Pending` and zero location counts. One simulation flag was true and eight were false. Results, error metadata, update time, simulation status and both item counts were null.

Those inventory reads did not verify populated errors, distribution results or simulation outcomes. These observations cannot establish enforcement, completion or absence of matches.

In paired 0.3.1 lab reads, braced GUIDs selected the same policies as plain GUIDs for DLP status, DLP diagnostics and both auto-label policy views. The default DLP policy inventory lookup matched only the plain GUID. Network share inventory was empty during these checks. Tests for malformed entries and blocked writes used offline fixtures.

### Auto-label test mode

On 2026-12-31, both lab policies returned null `TestModeStatus` and `TestModeVerdict` in inventory. For the same policy GUIDs, [`-AdminDetail`](usage-reference.md#auto-sensitivity-labeling) returned `Expired` for one and `Completed` for the other. Both reported zero `ItemsMatchedDuringTestMode`. Inventory showed `Pending` distribution for both. With distribution details requested, the expired policy reported `Error` and the completed policy reported `Success`. The 13 projected status fields for each policy matched a separate Admin read with `IncludeTestModeResults` and `DistributionDetail` enabled. These separate reads do not show a state transition. We did not inspect individual items or verify enforcement.

We also compared the lab root site with both policies’ SharePoint bindings. Each policy returned empty exception and adaptive scope arrays. The policy reporting `Error` had one `All` binding and returned `IncludedByAll`. The policy reporting `Success` had an empty inclusion array and returned `NotIncluded`. All 13 status fields still matched separate Admin reads. Populated auto-label exceptions and adaptive scopes have only been tested with fixtures. These results do not identify the location of a distribution failure.

### SharePoint policy scope comparison

At `784d1a2`, the [site comparison](usage-reference.md#compare-sharepoint-policy-scope) used the same lab root URL for all three policy families. Separate Admin detail reads found empty SharePoint exception and applicable adaptive scope arrays for all 12 policies.

| Family | Static SharePoint bindings | Configured scope for this site | Policy distribution |
| --- | --- | --- | --- |
| DLP | One policy with `All`, two with one other binding each, six with none | 1 `IncludedByAll`, 8 `NotIncluded` | All 9 reported `Success` |
| Auto-labeling | One policy with `All`, one with none | 1 `IncludedByAll`, 1 `NotIncluded` | `Error` for the included policy, `Success` for the other |
| Retention | No bindings on the one policy | 1 `NotIncluded` | `Success` |

None of the ten `NotIncluded` rows represented an explicit exception. The included auto-label policy reported an expired test. In a separate Admin check, its `DistributionResults` array held one nonempty string mentioning Exchange. The other auto-label policy returned an empty array. The text alone does not identify the affected workload or site. The reads did not open the site or establish effective protection. Populated exceptions, adaptive membership and site-specific distribution failures remain unverified in this comparison.

### Expired DLP simulation

On 2026-12-31, one of nine lab policies returned by `Get-PurviewDlpCompliancePolicy -WithDiagnostics` had `IsSimulationPolicy` set to true. Selecting **View simulation** for that policy in Purview sent an Admin `Get-DlpCompliancePolicy` request with the policy GUID as `Identity` and `DistributionDetail` set to true. A separate read through the module’s internal Admin helper at `419d4c2` returned the same GUID and detail values below.

| Field | Diagnostics inventory | Admin detail |
| --- | --- | --- |
| `SimulationStatus` | null | `Expired` |
| `MatchedItemsCount` | null | 0 |
| `TotalItemsCount` | null | 0 |
| `DistributionStatus` | `Pending` | `Success` |
| `DistributionSyncStatus` | `Success` | `Success` |

These separate reads do not establish a status transition. The expired simulation’s zero counters cannot establish that a scan completed or that no items matched. We blocked the subsequent `PurviewActivityData` request and did not inspect individual matches. Populated simulation results remain unverified.

### Explicit DLP SharePoint exclusion

On 2026-12-31 at `147a1da`, we created one disabled DLP policy without rules in the lab. It included `All` SharePoint sites and excluded the lab root site. The Admin detail response contained one exception with workload `SharePoint`. Its name matched the root URL after ignoring case and trailing slashes.

A separate [site lookup](usage-reference.md#check-a-sharepoint-site-against-one-dlp-policy) returned `SharePointScope = Excluded`. The policy GUID, `DistributionStatus` and `DistributionSyncStatus` matched the Admin detail response. This verifies exception precedence for that configuration. Neither status describes enforcement at the site.

The first two Admin reads after removal still showed the test policy. Two later Admin reads and the status inventory each returned nine policies, the original count, with the fixture absent. The final Admin and status inventories contained the same policy GUIDs.

### Exchange DLP sender scope

In one lab run, Exchange showed one member in a temporary distribution group. Purview recipient lookup confirmed its address and group type before [disabled policy creation](usage-reference.md#preview-a-sender-scoped-exchange-dlp-policy). Admin detail returned mode `Disable`, one `ExchangeLocation` binding named `All` and one `ExchangeSenderMemberOf` string containing the group address. The string included additional data. The extracted address resolved back to the distribution group.

A subject-specific rule under that disabled policy returned the expected subject token and one alert recipient. One alert policy had a `DlpRuleId` matching the rule’s immutable ID and notifications enabled only for the lab operator. The policy stayed disabled and no test message was sent. This verifies configuration only. Sender enforcement and a populated Standard alert remain unverified.

In a separate lab run, we enabled a policy by GUID after verifying its single sender group, unique subject condition and sole lab notification recipient. Across eight Admin detail reads, the mode was `Enable`, the Exchange location and sender binding were unchanged, and `DistributionStatus` remained `Pending`. We sent no message. The timing of distribution and the resulting alert behavior remain unknown.

We requested disablement, then removed the rule and policy. The first two inventory checks still showed both. The third showed neither. After group removal, the original GUID sets matched for all nine DLP policies, 13 rules, 59 alert policies and one distribution group.

### Retention policy location and status

On 2026-12-31, the retention policies page at `/datalifecyclemanagement/retention` showed **Enabled (Success)** and **Exchange mailboxes** for one lab policy. A separate Admin detail read with `DistributionDetail` returned one `All` Exchange binding, no Exchange exceptions and no adaptive scopes. The [location lookup](usage-reference.md#sensitivity-labels-and-retention) returned `IncludedByAll` for the lab mailbox address with and without `-IncludePolicyStatus`.

The additional fields matched the Admin response. `Enabled` was true, `DistributionStatus` was `Success` and `DistributionSyncStatus` was `Unknown`. The portal comparison covers the workload and displayed policy status. Effective retention on an individual mailbox remains unverified.

### DLP rule membership

[Scoped rule lookup](usage-reference.md#verify-rules-for-one-dlp-policy) uses the existing DLP Admin API context and rule inventory. In a lab with nine policies, all 13 inventory rules had blank parent names and zero policy GUIDs. Two selections of one synthetic policy each returned one rule with the selected parent GUID, matching rule and Exchange object GUIDs, and no continuation. Multi-page results remain unverified and the command rejects continuation signals. This lookup establishes configured membership only.

### DLP rule and alert policy identifiers

In one isolated SharePoint lab policy on 2026-12-31, the full Admin rule's `ProtectionAlertId` dependency matched the alert policy's `Guid`. In the reverse direction, `Get-PurviewAlertPolicy` returned a `DlpRuleId` that matched the full rule's `ImmutableId`. The rule's `Guid` was different. The [scoped rule lookup](usage-reference.md#verify-rules-for-one-dlp-policy) returned that same rule `Guid`.

Joining `DlpRuleId` directly to the scoped rule's `Guid` would miss this association. This comparison covers configured policies and rules only. The identifiers available on individual alerts remain unverified.

A separate lab check across nine policy scopes found 13 rules with distinct assigned `ImmutableId` values. All 13 matched inventory by rule GUID. The inventory returned the zero GUID for every `ImmutableId`. Of 59 alert policies, six reported a `DlpRuleId`. Five matched a scoped immutable ID and none matched a rule GUID. The sixth reference remains unresolved. The [policy map](usage-reference.md#map-dlp-rules-to-policies) can include the scoped IDs without extra reads.

A follow-up read returned 59 alert policies with `LastPage = true`, `RecordCount = 59` and `TotalResultCount = -1`. The reader returned the same 59 IDs and names, and `-EnabledOnly` matched the 58 IDs with `Disabled = false`. All six scoped `ProtectionAlertId` references matched visible alert policies. Five pointed back to the expected scoped immutable ID. The sixth alert policy predated the current rule. Its `DlpRuleId` did not match any visible rule GUID or scoped immutable ID. The reason remains unknown.

### DLP policy sync status

The [status view](usage-reference.md#check-dlp-policy-status) uses the existing DataInsights policy detail read. Across eight existing policies, `DistributionSyncStatus` was `Success` and the portal showed **Sync completed**. A new policy returned `Pending` for that field and showed **Sync in progress**. The nine-row response reported `LastPage = true`, `RecordCount = 9` and `TotalResultCount = -1` (unknown). All nine reported `DistributionStatus` as `Pending` and null `SimulationStatus`. All three location counts were zero on the existing policies. These observations do not verify deployment, enforcement, failure details or simulation results.

On 2026-12-31, a [comparison by policy GUID](usage-reference.md#compare-dlp-distribution-reports) at `6c631d9` found the same difference for all nine distinct policies. The `-Status` inventory returned `DistributionStatus = Pending`, while each subsequent `-AdminDetail` read returned `DistributionStatus = Success`. Both sources reported `DistributionSyncStatus = Success` for every policy. These sequential reads do not show when distribution changed or whether the controls took effect.

### DLP Alerts Standard tab

On 2026-12-28 the native Purview page `/datalossprevention/alertspage` showed **“No alerts to show”** on the Standard tab. Repeated `GET /apiproxy/di/find/Alert` requests with `pagesize=200` returned HTTP 200. The JSON body had `ResultCode: 204`, `ResultData: null`, `LastPage: true`, both counts at `-1` and empty error strings. The counts do not establish a numeric total.

For an offline comparison, use the [sanitized fixture](../tests/node/fixtures/dlp-alert-empty.json) as the input format. Verify that `query.tenantid`, `body.DataType`, `body.Database`, `body.WaterMark` and `body.Session` are strings, then replace each value with exactly `[redacted]`. Preserve all key names and all other non-date values, including the decoded filter’s outer spaces. Key order does not matter. For a given selection, only the two filter dates may vary. Use UTC timestamps with millisecond precision and a start strictly before the end. Run `node build/check-dlp-alert-empty.js < sanitized.json` from the repository root in Bash. Exit code 0 means the observation matches. Any mismatch or invalid input returns 1.

A read-only recheck on 2026-12-29 covering the preceding 30 days again returned HTTP 200, a body code of 204, null result data, a terminal page and both counts at -1.

On 2026-12-31, the Standard list request returned HTTP 403 for a disposable account before its temporary List Viewer assignment. The page still showed an error after assignment. The second HTTP status was unconfirmed. Treat access failures separately from a successful empty list.

On 2026-12-31, the **Standard** tab sent the following clauses when we selected one value at a time in the lab. The requests used `pagesize=200` and placed the clauses after the UTC date bounds and before `ExcludeSimulationAlerts eq true`.

| Filter | Portal selection | Request clause |
| --- | --- | --- |
| Alert severity | High | `AlertSeverity any 2` |
| Alert severity | Medium | `AlertSeverity any 1` |
| Alert severity | Low | `AlertSeverity any 0` |
| Alert status | Active | `AlertStatus any 1` |
| Alert status | Investigating | `AlertStatus any 2` |
| Alert status | Resolved | `AlertStatus any 3` |
| Alert status | Dismissed | `AlertStatus any 4` |

Selecting High and Low with Active and Resolved sent `AlertSeverity any 2,0 and AlertStatus any 1,3`. Switching to Medium and Dismissed sent `AlertSeverity any 1 and AlertStatus any 4`. The portal returned HTTP 200 with a terminal page, body code 204, null result data and both counts at `-1` for each observed filter. Separate requests through the module’s internal proxy helper returned the same empty result for both combinations. The offline checker defaults to the original unfiltered request. For a filtered capture, pass the exact portal selection from the table or one of the two observed combinations. For example, run `node build/check-dlp-alert-empty.js High < sanitized.json` or `node build/check-dlp-alert-empty.js 'High,Low+Active,Resolved' < sanitized.json`. The other combination is `Medium+Dismissed`. The checker rejects unobserved selections and changes in clause order. A match verifies the request and empty response shape only. Populated alert filtering remains unverified.

These observations establish how the portal sends the filters. A populated window is still needed to verify which rows match, stable IDs, continuation, detail navigation and any Defender handoff. Minimum permissions and license remain unknown. The empty response alone cannot establish access or completeness.

### Data Explorer aggregates

On two independent visits to the native Data Explorer page at `/datalossprevention/investigation/multicloudcontentexplorer`, the portal sent four requests per visit to `POST /apiproxy/purviewplatform/api/v1/insight/GetTypeAggregatesV2` with no query string. Each body contained only `type`, once each for `SensitiveInformationType`, `Sensitivity`, `Retention` and `TrainableClassifier`.

Every request returned HTTP 200 with exactly three fields. `AggregateType` matched the requested type and both arrays were empty. One sanitized request and response pair follows.

```json
{
  "requestBody": { "type": "Sensitivity" },
  "responseBody": {
    "AggregateType": "Sensitivity",
    "Records": [],
    "SnapshotTimeStamps": []
  }
}
```

**Sensitivity labels** and **Sensitive info types** both showed “No data available”. No file was opened. These observations establish neither a measured zero nor a reporting timestamp.

A read-only recheck on 2026-12-29 again returned empty records and timestamps for all four types. The separate Home overview returned seven sensitive information workload rows and one snapshot. Those rows cannot validate Data Explorer classification counts.

On 2026-12-31 a disposable account initially received four HTTP 200 responses with empty records and timestamps. After verifying its sole temporary role group assignment, **Content Explorer List Viewer**, we repeated the check. Two visits returned the same numbers of records and snapshots. The session began before the latest grant, so this comparison does not establish propagation time or minimum permissions.

| Classification | Records | Snapshots | Displayed item counts on the second visit |
| --- | ---: | ---: | --- |
| Sensitive info types | 49 | 1 | 587, 86, 55, 54, 50 |
| Sensitivity labels | 2 | 1 | 12, 1 |
| Trainable classifiers | 11 | 1 | 120, 105, 20, 20, 20 |
| Retention labels | 0 | 0 | Unavailable |

The displayed counts matched the highest `Count` values in the same responses. This compares numbers only. Each of the 62 records had an `Id`, a null `Name` and a nonnegative integer `Count` equal to the sum of its `WorkloadCount` values. Each populated response supplied a `SnapshotTimeStamps` entry with `CloudName` and `Timestamp`. Timestamps differed across types. We did not verify a displayed reporting time, individual classification names, workload keys or location totals.

No items were opened. We verified zero group members and assignments after removal, removed both temporary authentication methods and confirmed the account was absent from active users.

On 2026-12-31, with temporary List Viewer membership verified for a lab operator, `Get-PurviewDataExplorerAggregate` at `b0d9d1f` returned the same 62 classification IDs and counts as separate aggregate requests. The highest counts matched the portal values above. Retention returned empty arrays. Each populated type returned one snapshot, but timestamps differed between requests. This verifies the observed counts across reads, without establishing a common reporting time. We removed the temporary membership and verified that the group was empty again.

In a follow-up with temporary List Viewer access, the portal grouped items by data source from the loaded aggregate responses. The 62 populated records had 85 workload entries. For each record the sum matched `Count`. The selected counts below were unique across those responses.

| Classification and total | Data sources shown in the portal |
| --- | --- |
| Sensitive info type, 587 | Exchange 398, OneDrive 189 |
| Sensitive info type, 86 | Copilot 3, OneDrive 33, SharePoint 16, Teams 34 |
| Sensitivity label, 12 | Exchange 10, OneDrive 1, SharePoint 1 |

The distinct counts identify `M365;EXO` as Exchange, `M365;ODB` as OneDrive, `M365;SPO` as SharePoint, `M365;Teams` as Teams and `M365;Copilot` as Copilot in these responses. Separate module reads matched 49 of 49 sensitive info type IDs to `Get-PurviewDlpSensitiveInformationType` by `Id`. Both sensitivity label IDs matched `Get-PurviewSensitivityLabel` by `Guid` and `ImmutableId`, with no matches by `Id`. This workload comparison did not establish the portal reporting time, location-level grouping or populated retention labels.

### Data Explorer snapshot comparison

On 2026-12-31 we compared two native Data Explorer responses with `Get-PurviewDataExplorerAggregate -IncludeWorkloadCounts` at `a30dca8`. The lab operator had temporary Content Explorer List Viewer access. We supplied the original HTTP 200 response text from each portal `GetTypeAggregatesV2` POST to the reader through a local HTTP mock. This kept the classification filter and reporting snapshot fixed for each comparison.

| Type | Snapshot returned by the portal (UTC) | ID and count pairs matched | Counts on buttons checked by name |
| --- | --- | ---: | --- |
| Sensitivity | `2026-12-31T08:26:26.4297490Z` | 2 of 2 | 12, 1 |
| SensitiveInformationType | `2026-12-31T08:26:28.2892189Z` | 49 of 49 | 587, 86, 55, 54, 50 |

The reader preserved each cloud name and timestamp string. Separate live PowerShell requests returned the same leading counts with different timestamps. We could not verify a time displayed in the grid. Keep the snapshot with its classification type when comparing results. Neither a shared timestamp across types nor the age of the underlying data follows from matching counts.

### Data Explorer SharePoint locations

On 2026-12-31, with temporary Content Explorer List Viewer access, we compared the portal's classification buttons against the type definitions and aggregates loaded by that page. For the displayed rows, both the name and count matched for five sensitive info types, two sensitivity labels and five trainable classifiers. The portal's `GetTypesV2` response mapped every populated aggregate ID to one `TagRecords` entry within its type. Separate reads with `Get-PurviewClassificationType` matched all 49 sensitive info types, two labels and 11 classifiers by ID. No retention label had a populated aggregate.

Selecting SharePoint for one classification sent a `GET` to `/apiproxy/purviewplatform/api/v1/insight/GetTypePathAggregatesItems`. We allowed only the root request with the selected `type`, `id` and `name`, `source=SPO`, `group=M365` and empty `pagingContext`, `searchString` and `filter`. We blocked other proxy reads at this step. We did not open a location or an item.

| Selection | SharePoint count | Location rows | Items per location |
| --- | ---: | ---: | --- |
| Sensitivity label | 1 | 1 | 1 |
| Sensitive info type | 16 | 3 | 10, 5, 1 |

Both responses returned HTTP 200, empty `FileItems`, null `PagingContext` and `MorePagesAvailable` set to false. Each `FolderItems` name and count matched a displayed location and item count. The names were site URLs. We omitted them from the evidence. The top-level `Count` was null and the top-level `Id` differed from the selected classification ID. The sensitive info type response contained 14 `TagAggregates` entries. Only one matched the selected ID and its count was 16.

Separate requests using the module's Content Explorer page helper reproduced both sets of counts and returned one matching tag per selection. The sensitive info type response had no top-level timestamp, and we could not verify a reporting time in the grid. These observations cover two terminal SharePoint root results. They leave paging, deeper paths, other data sources and reporting-time equivalence open.

A separate List Viewer check selected a trainable classifier with 120 SharePoint items. The portal's SharePoint root request returned two locations with 60 items each. Both names and counts matched the grid. The selected tag total was 120, with no file rows, no continuation and no top-level timestamp observed. This comparison covers one classifier and a single terminal page.

### SharePoint location snapshot comparison

On 2026-12-31, we selected a sensitivity label and a sensitive info type in separate portal sessions with temporary Content Explorer List Viewer access. For each selection, we replayed the portal’s aggregate, classification definitions and terminal SharePoint root response through a local HTTP mock with `Get-PurviewDataExplorerLocation -IncludeAggregateSnapshots`. This kept the root filters and the classification snapshot fixed during each comparison. The reader made three mock requests per selection.

| Selection | SharePoint total shown in the portal | Site counts in the root response | Site rows matched by the reader |
| --- | ---: | --- | ---: |
| Sensitivity label | 1 | 1 | 1 of 1 |
| Sensitive info type | 16 | 10, 5, 1 | 3 of 3 |

The reader matched the selected classification ID, each site URL and count, and the exact cloud name and timestamp string from each aggregate. All four site names matched the corresponding portal grids. We could not confirm the three individual count cells in the sensitive info type grid during this replay. Neither root returned file rows. We opened no sites or files.

The timestamp identifies the classification aggregate used to check the SharePoint total. The comparison does not establish when each site was measured or whether the portal displays that time.

### Activity Explorer paging

The portal’s December 23–28, 2026 Alaska calendar selection sent `2026-12-23T09:00:00.000Z` through `2026-12-29T08:59:59.999Z` with `Activity = Any`. The grid showed 40 data rows. Its Location column counted 36 Endpoint and 4 Microsoft 365 Copilot rows. With the same bounds and `-PageSize 100`, `-WorkloadSummary` returned 36 Endpoint devices and 4 Copilot records in one terminal page. The portal sent requests with page sizes 100 and 50. We could not identify which populated the grid.

`-ActivitySummary` returned 36 Archive created and 4 Copilot Interaction records. The grid’s two activity counts matched, but the portal label for the larger group was unconfirmed. Both module summaries matched independent tallies of their own responses with no repeated identities. This comparison covers the displayed rows in one window.

In a seven-day read on 2026-12-30, `-ActivitySummary` returned 40 records in two groups of 36 and 4 at both page sizes. At size 25, two pages included one repeated `RecordIdentity`. At size 100, one page contained no repeats. A one-page cap at size 25 returned 24 records and set `LimitReached`. A separate `-WorkloadSummary` read returned 40 records in two groups. All four summaries matched independent counts of the responses used for each call. Equal totals across searches do not establish identical results.

The [workload summary](usage-reference.md#activity-explorer-workload-counts) counts activity records within the requested page limit. A seven-day lab read on 2026-12-29 returned 48 records across two workloads with no missing or repeated identities. An independent tally of the same responses matched the summary at page sizes 25 and 100, with workload counts of 40 and 8. A one-page cap at size 25 returned 24 records and flagged the limit. Separate searches over the same window sometimes returned different rows.

For a seven-day window defined by `$end = [datetime]::UtcNow` and `$start = $end.AddDays(-7)`, `$first = Search-PurviewActivityExplorer -StartTime $start -EndTime $end -AsPage -PageSize 1` returned one record. Running `$params = $first.NextPageParameters` followed by `Search-PurviewActivityExplorer @params` returned one more. Both pages reported `HasMorePages: true`. The two distinct, nonempty `RecordIdentity` values matched the first two in order at `-PageSize 50` for the same window.

Three separate seven-day UTC runs at `-PageSize 50` each returned 49 records with `HasMorePages: true`, then 9 on the terminal page. In the first run, `HasMorePages: false` and null `NextPageParameters` together indicated the end of continuation.

The first run had 58 distinct, nonempty `RecordIdentity` values. In the second, all 58 records had IDs, but one ID repeated (57 distinct). In the third, the pages had no overlap and the 58 distinct IDs exactly matched the ID set from a single terminal `-PageSize 100` request with identical UTC bounds.

In a live check, `-AsPage -PageSize 50 -MaxPages 1` stopped at 49 records with `LimitReached` true. A one-page resume returned the final 9. With `-MaxPages 2`, the second page was terminal, so `LimitReached` was false. All 58 distinct IDs matched a single `-PageSize 100` request for the same UTC window. This run had no missing or repeated IDs.

A terminal page establishes only that continuation ended. It cannot establish uniqueness or a complete source inventory. The repeat alone establishes neither its cause nor whether any records were dropped.

## Audit, investigations and insider risk

### Audit job state and zero results

On 2026-12-31, we submitted one uniquely named lab search in the portal. During the first check, the matching history row reported `Active`, a zero `totalItemCount` and a non-null `completedTimeUtc`. `Get-PurviewAuditSearchJob` returned `Active` and `Get-PurviewAuditSearchEvent` rejected the read at its completion check.

On the next check, the search had status `Succeeded` and still reported zero items. The event read succeeded with zero rows. Offline tests also verify that `Pending`, `Failed` and `Expired` stop the read before an event request. We did not observe those three statuses in this run.

### Audit CSV comparison

On 2026-12-31, the portal and module used the same lab account and tenant for a completed search from 2026-12-26 00:00 UTC to 2026-12-28 00:00 UTC. The portal showed two results. The history row’s `exportStatus` was initially null even though the search had succeeded. After export, the module reported `Completed` while the open portal view still showed progress. Reopening the results exposed **Download file**.

The CSV and `Get-PurviewAuditSearchEvent` each returned two rows with two distinct record IDs. Their SHA-256 digests matched after converting the IDs to lowercase hyphenated GUIDs, sorting, and joining with LF and no trailing newline. This checks event identity for one small export. The 13-page comparison below used portal pages.

### Investigation coverage

| Portal task | 0.3.1 source coverage | Remaining work |
| --- | --- | --- |
| [Audit searches](https://learn.microsoft.com/en-us/purview/audit-search) and [exports](https://learn.microsoft.com/en-us/purview/audit-log-export-records) | Audit configuration, retention and history. `Get-PurviewAuditSearchResult` returns jobs. `Get-PurviewAuditEventAggregate` groups those jobs. Commands introduced in 0.2.0 [look up one job](usage-reference.md#look-up-an-existing-audit-search-job) and [read event metadata across up to 20 pages](usage-reference.md#read-events-from-a-completed-audit-search). Live validation confirmed that `Get-PurviewAuditSearchEvent` returned the same 1,838 distinct record IDs as the portal’s 13 pages. SHA-256 digests matched after lowercasing each GUID, sorting and joining with LF separators. A 12-page cap failed without output. Completed jobs with zero events emitted no rows. A separate [two-event export](#audit-csv-comparison) matched both record IDs. | Check larger exports and restricted access. Later add job submission and cancellation if supported. |
| [eDiscovery access](https://learn.microsoft.com/en-us/purview/edisc-compliance-boundaries) | Cases, case administrators and role mappings. In 0.4.0 development, [find Standard cases for a role group](purview-read-endpoints.md#cases-for-a-role-group). | **Gap.** Listing all members and groups for one case, scoped access, data sources and custodians. **Verify** administrative unit and compliance boundary effects. Case administrators alone cannot establish case membership. |
| [Holds](https://learn.microsoft.com/en-us/purview/edisc-hold-report) and [processes](https://learn.microsoft.com/en-us/purview/edisc-process-managers) | Compliance case, hold policy, case hold rule, search and search action commands | **Gap.** Hold distribution reports, location failures, case process queue, collection statistics and export readiness. Reconcile modern case IDs with compliance search IDs. |
| [Review sets](https://learn.microsoft.com/en-us/purview/edisc-review-set-manage) | Case and search inventory | **Gap.** Review sets, loads, queries, tags, analytics status and export manifests. Do not retrieve legal content by default. |
| [Communication Compliance](https://learn.microsoft.com/en-us/purview/communication-compliance-investigate-remediate) | Policies, overview, settings, notice templates and supervisory review commands | **Gap.** Alerts, review queues, assigned reviewers, resolution and escalation history. **Verify** policy continuation beyond the first window. Separate notice creation from sending a notice. |
| [Insider Risk Management](https://learn.microsoft.com/en-us/purview/insider-risk-management-adaptive-protection) | Policy metrics, indicators, profiles, settings, tags and activity aggregates | **Gap.** Alerts, cases, workload queues, risk-level policy configuration and Adaptive Protection integrations. **Verify** inventory completeness. Preserve pseudonymization. |
| [Forensic evidence](https://learn.microsoft.com/en-us/purview/insider-risk-management-forensic-evidence-configure) | Endpoint DLP evidence collection settings address a separate feature | **Gap.** Insider Risk evidence policy, approval status and device health. Exclude recordings and playback from default inventory. |
| [Data Security Investigations](https://learn.microsoft.com/en-us/purview/data-security-investigations-get-started) | `Get-PurviewInvestigation` lists and filters investigations | **Gap.** Scope, searches, evaluation status, aggregate findings, mitigation history and consumption. Keep paid analysis and mitigation out of ordinary reads. |

## AI, posture and administration

| Portal task | 0.1.0 starting point | Remaining work |
| --- | --- | --- |
| [Current DSPM](https://learn.microsoft.com/en-us/purview/data-security-posture-management-learn-about) | Security overview, AI baseline, recommendations, oversharing assessment and action status | **Verify** classic versus current resource IDs. **Gap.** Objectives, asset explorer, setup tasks, risk assessments, remediation progress and report trends. |
| [AI observability](https://learn.microsoft.com/en-us/purview/data-security-posture-management-learn-about) | AI workspace, Copilot data sharing setting and agent risk aggregates | **Gap.** Individual app and agent inventory, cloud and local coverage, agent activity and sensitive-data exposure summaries. Do not collect prompts or responses by default. |
| [Security Copilot agents](https://learn.microsoft.com/en-us/purview/copilot-in-purview-agents-overview) | AI Hub status and recommendations | **Gap.** Triage and Posture agent availability, configuration, execution history, partial outcomes and usage. Distinguish agents managing security from agents under observation. |
| [Compliance Manager](https://learn.microsoft.com/en-us/purview/compliance-manager-improvement-actions) | Assessments, regulations, templates, actions, automation and overview | **Verify** owner, test status and score fields. **Gap.** Assessment-to-control relationships, evidence metadata, testing history, action assignment and remediation tracking. |
| [Home and Settings](https://learn.microsoft.com/en-us/purview/purview-portal) | Tenant context, tasks, announcements, account features, overview cards and settings split across solutions | **Verify** tenant-visible solutions and settings by role. **Gap.** Search across users and resources, recommendation progress and a cross-solution configuration report. Defer navigation preferences and learning cards. |
| [Roles and scope](https://learn.microsoft.com/en-us/purview/purview-portal) | Roles, groups, members, role assignments, administrative units and selected permission tests | **Gap.** Explain observed access by resource, assignments and scope. Separate inferred rights from a successful operation. Track role, license and tenant limitations independently. |
| [Usage and billing](https://learn.microsoft.com/en-us/purview/purview-billing-models) | Premium usage, billing configuration, accounts and SKUs | **Verify** which meters the portal exposes. **Gap.** Per-solution consumption, usage trends and billing readiness. Keep actual Azure charges distinct from portal usage estimates. |
| Connectors and ingestion | `Get-PurviewDataConnector`, `Get-PurviewDataConnectorStatus`, cloud app connectors | **Verify** per-connector job detail. **Gap.** Cross-connector failure history, freshness, affected solutions and configuration drift. No connector credentials in reports. |

## Retention and records

| Portal task | 0.3.1 source coverage | Remaining work |
| --- | --- | --- |
| [Retention and policy lookup](https://learn.microsoft.com/en-us/purview/retention) | Policies, rules, labels, label policies, adaptive scopes, app policies and rules. The [location lookup](usage-reference.md#sensitivity-labels-and-retention) checks configured Exchange, SharePoint and OneDrive bindings across up to 100 policies. | [Policy status](#retention-policy-location-and-status) verified for one Exchange example. **Gap.** Effective policy application by location, distribution failures, resolved scope membership and label publication status. Distinguish configured scope from observed application. |
| [Records and disposition](https://learn.microsoft.com/en-us/purview/disposition) | Settings, file plan property commands, retention events, disposition statistics | **Gap.** Event types and processing results, pending reviews by stage, reviewers, due dates, decision history and proof of disposition. Defer approval and destruction. |
| [Priority cleanup](https://learn.microsoft.com/en-us/purview/data-lifecycle-management) | Retention and compliance search actions | **Gap.** Policy inventory, simulations, approval chain and job state. A search purge is a different operation. Keep irreversible execution outside the initial scope. |
| [Archive, import and legacy controls](https://learn.microsoft.com/en-us/purview/data-lifecycle-management) | Exchange retention tags and policies, journaling, transport rules and connectors | **Verify** portal ownership of archive status, inactive mailboxes and PST import jobs. Leave Exchange-only administration with its native tools. |

## Data governance

| Portal task | 0.1.0 starting point | Remaining work |
| --- | --- | --- |
| [Unified Catalog](https://learn.microsoft.com/en-us/purview/unified-catalog) | Catalog overview, type definitions, `Search-PurviewCatalog`, custom tags | **Gap.** Governance domains, owners, products, critical data elements, glossary terms, objectives and relationships. Validate each against the current catalog experience. |
| [Data quality and estate health](https://learn.microsoft.com/en-us/purview/unified-catalog) | Catalog overview | **Gap.** Quality rules, profiling and run results, scores, health controls, actions and owners. Keep scan execution separate from history. |
| [Data Map](https://learn.microsoft.com/en-us/purview/data-map-scan-data-sources) | Account and collection permissions, catalog search and classifications | **Gap.** Domains and collections, registered sources, scan rules, schedules, run failures, integration runtimes and asset lineage. Report inaccessible collections as unknown. |
| [Access and sharing](https://learn.microsoft.com/en-us/purview/how-to-workflow-manage-requests-approvals) | Received shares and collection permissions | **Verify** current versus classic workflows. **Gap.** Sent shares, access policies, requests, approval history and expiry. Preserve the distinction between catalog visibility and data access. |

## Scope boundaries

- Treat Content Search as part of eDiscovery. Track a portal handoff separately from a missing command. [Microsoft's portal guide](https://learn.microsoft.com/en-us/purview/purview-portal) identifies relocated features and related portals, including Priva, Defender, Fabric and Service Trust.
- Record which settings can actually be read in Purview before planning commands for adjacent services such as [Customer Key](https://learn.microsoft.com/en-us/purview/customer-key-manage). A link to another service does not justify a new permission requirement.
- Count a task as verified only for the tested operation, scope and version. Start with aggregate or configuration reads. Evidence access, approval decisions and changes to enforcement each require their own qualification.

[Return to the delivery sequence](roadmap.md)
