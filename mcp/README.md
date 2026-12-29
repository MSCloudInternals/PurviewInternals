# Read-only PurviewInternals MCP server (1.0.0-rc.1)

This optional local stdio server gives one operator bounded, read-only access to Microsoft Purview. It uses a dedicated PowerShell process and a single tenant session. Run it from a trusted checkout alongside the sibling `PurviewInternals` module.

## Available tools

The server exposes 100 read-only tools.

| Tool | Scope |
| --- | --- |
| `purview_list_sensitivity_labels` | Sensitivity labels and their priorities |
| `purview_list_sensitivity_label_policies` | Sensitivity label policy summaries |
| `purview_list_auto_sensitivity_label_policies` | Auto-sensitivity label policy summaries |
| `purview_list_auto_sensitivity_label_rules` | Auto-sensitivity label rules with an optional exact `policy` name or ID |
| `purview_list_retention_labels` | Retention labels and duration in days |
| `purview_list_retention_policies` | Retention policy summaries |
| `purview_list_exchange_retention_policies` | Exchange retention policy names, IDs, default flags and linked tag counts |
| `purview_list_exchange_retention_tags` | Exchange retention tag names, IDs, types, actions, age limits and enabled flags |
| `purview_list_journal_rules` | Journal rule names, IDs, journaling addresses, scopes and enabled flags |
| `purview_list_management_roles` | Management role names, IDs, types and descriptions with an optional `roleType` filter |
| `purview_list_retention_label_policies` | Retention label policy summaries |
| `purview_list_retention_rules` | Retention rules with an optional exact `policy` name or ID |
| `purview_list_app_retention_policies` | App retention policy summaries |
| `purview_list_app_retention_rules` | App retention rules with an optional exact `policy` name or ID |
| `purview_list_hold_compliance_policies` | Hold compliance policy summaries |
| `purview_list_supervisory_review_policies` | Supervisory review policy summaries |
| `purview_list_supervisory_review_rules` | Supervisory review rules with an optional exact `policy` name or ID |
| `purview_list_retention_events` | Retention event summaries with type, status and creation time |
| `purview_list_file_plan_departments` | File plan departments with names and descriptions |
| `purview_list_role_definitions` | Purview role IDs, names, role types and enabled, built-in and custom flags |
| `purview_list_file_plan_authorities` | File plan authority IDs, names, read-only flags and property types |
| `purview_list_file_plan_categories` | File plan category IDs, names, read-only flags and property types |
| `purview_list_file_plan_citations` | File plan citation IDs, names, read-only flags, property types and jurisdictions |
| `purview_list_file_plan_reference_ids` | File plan reference IDs, names, read-only flags and property types |
| `purview_list_file_plan_subcategories` | File plan subcategory IDs, names, read-only flags and property types |
| `purview_list_communication_compliance_notice_templates` | Notice template IDs, names, creation and last modification times |
| `purview_list_protection_compliance_policies` | Protection compliance policy IDs, names, modes and enabled flags |
| `purview_list_insider_risk_tags` | Insider Risk tag IDs, names, types and categories |
| `purview_get_device_health` | Updated devices in the last day and device counts over 1, 3, 7 and 30 days |
| `purview_list_entra_roles` | Entra role summaries with assignment status and member counts |
| `purview_list_role_groups` | Role group names, IDs, built-in and enabled flags, and role counts |
| `purview_list_dlp_keyword_dictionaries` | DLP keyword dictionary names, IDs and descriptions |
| `purview_list_dlp_policies` | DLP compliance policy summaries |
| `purview_list_dlp_rules` | DLP compliance rules with an optional exact `policy` name or ID |
| `purview_list_sensitive_information_types` | Sensitive information types with an optional literal `nameContains` filter |
| `purview_list_alert_policies` | Alert policies with optional `severity` and `enabledOnly` filters |
| `purview_list_adaptive_scopes` | Adaptive scope names, IDs and location types |
| `purview_list_insider_risk_policies` | Insider risk policy summaries |
| `purview_list_insider_risk_indicator_profiles` | Insider risk indicator profile names and IDs |
| `purview_list_information_barrier_policies` | Information barrier policy summaries |
| `purview_list_information_barrier_segments` | Information barrier segment names, IDs and states |
| `purview_list_trainable_classifiers` | Trainable classifier names, IDs and types |
| `purview_list_communication_compliance_policies` | Communication compliance policy names, IDs and states |
| `purview_list_ediscovery_cases` | eDiscovery case names, IDs and statuses |
| `purview_list_audit_log_retention_policies` | Audit log retention policy names, IDs, durations, priorities and enabled states |
| `purview_list_compliance_searches` | Compliance search summaries with an optional exact `case` name or ID |
| `purview_list_compliance_search_actions` | Existing search action summaries with optional exact `searchName` and `action` filters |
| `purview_list_compliance_cases` | Compliance case summaries with an optional exact `status` filter |
| `purview_list_compliance_manager_assessments` | Assessment names, groups, products, regulations and template IDs with optional exact `regulationName` and `groupName` filters |
| `purview_list_compliance_manager_improvement_actions` | Improvement action IDs, titles, services, statuses and scores with optional exact `serviceName` and `actionStatus` filters |
| `purview_list_management_role_assignments` | Role, assignee type, assignment method and enabled state with an optional exact `role` filter |
| `purview_list_role_assignment_policies` | Role assignment policy names, IDs, default flags, descriptions and assigned role counts |
| `purview_list_case_hold_rules` | Case hold rule names, rule IDs, policy references and enabled and disabled flags with an optional exact `policy` filter |
| `purview_list_transport_rules` | Exchange transport rule names, IDs, states, modes, priorities and descriptions with optional exact `state` and `mode` filters |
| `purview_list_accepted_domains` | Exchange accepted domain names, IDs, domain names, types and default flags |
| `purview_list_insider_risk_policy_scoring_defaults` | List Insider Risk scoring scenarios and grouping category counts |
| `purview_get_insider_risk_onboarding_checklist` | Read Insider Risk onboarding checklist status |
| `purview_get_data_security_overview` | Read cloud, workload and unprotected item counts |
| `purview_list_inbound_connectors` | List inbound connector IDs, names, types, enabled flags, TLS requirements and comments |
| `purview_list_outbound_connectors` | List outbound connector IDs, names, types, enabled flags, TLS settings, MX flags and comments |
| `purview_list_remote_domains` | Exchange remote domain names, IDs, domain names and auto-forward and auto-reply flags |
| `purview_list_device_tenant_policies` | Device tenant policy names, IDs, enabled flags, modes and comments |
| `purview_list_device_configuration_policies` | Device configuration policy IDs, names, modes and enabled flags |
| `purview_list_communication_compliance_settings` | Setting types, IDs and UTC creation and modification timestamps |
| `purview_get_information_barrier_analytics_settings` | Risk spotlighting analytics status and description |
| `purview_get_compliance_manager_tenant_filters` | Eligible filter category count and up to 50 category summaries |
| `purview_get_insider_risk_settings` | Policy, custom indicator and supported machine counts, onboarding, cloud app and alert sharing flags |
| `purview_list_dlp_sit_rule_packages` | Sensitive information type rule package IDs, names, default flags, versions, publishers and rule pack IDs |
| `purview_get_audit_overview` | Audit and unified logging flags, total search count and whether more search pages exist |
| `purview_get_communication_compliance_overview` | Maintenance and CCS redirect flags, total, system and custom policy counts, notice template and setting counts |
| `purview_list_data_connectors` | Catalog IDs, display names, categories, publishers, built-in and preview flags |
| `purview_list_subscribed_skus` | License IDs, SKU IDs and part numbers, capability status, consumed and enabled prepaid units, and applicability |
| `purview_list_directory_roles` | Directory role IDs, display names and role template IDs |
| `purview_list_service_announcement_messages` | Message IDs, titles, categories, severity, major change flags, start and last modification times |
| `purview_list_conditional_access_policies` | Policy IDs, display names, states, creation and modification times |
| `purview_list_mcas_app_connectors` | MCAS app connector IDs, names, status and app IDs |
| `purview_list_administrative_units` | Unit IDs, display names, membership types, visibility and member management restrictions |
| `purview_get_ocr_settings` | OCR mode, enabled and usage blocking flags, estimation and distribution status, and distribution sync status |
| `purview_get_dlp_settings` | Application, printer, file extension and removable media group counts, advanced classification, file auditing and daily bandwidth limits |
| `purview_get_records_management_settings` | Record versioning, SharePoint and OneDrive deletion, and property editing flags |
| `purview_get_dlp_alert_insights` | UTC reporting interval and aggregate policy, rule and alert counts |
| `purview_get_data_connector_status` | License, service, storage and overall readiness flags and in-use job count |
| `purview_get_organization_config` | Exchange organization names, audit, OAuth and MailTips flags, and default public folder age limit |
| `purview_list_compliance_manager_regulation_templates` | Compliance Manager regulation template IDs, names, categories, certifications and premium flags |
| `purview_list_dlp_edm_schemas` | Exact Data Match schema IDs, names, descriptions, data store names and timestamps |
| `purview_get_transport_journaling_config` | Voicemail journaling flag and whether a report NDR destination is configured |
| `purview_list_ediscovery_case_admins` | Case administrator IDs, role names and types when available |
| `purview_get_insider_risk_activity_aggregates` | Number of sensitive-labeled activity aggregates |
| `purview_get_insider_risk_agent_risk_aggregates` | Number of agent risk level aggregates |
| `purview_get_insider_risk_indicator_limits` | Overall and per-indicator variant limits |
| `purview_list_ediscovery_role_mappings` | eDiscovery role IDs, display names, names, types and role group counts |
| `purview_get_insider_risk_tenant_status` | Insider Risk onboarding, alert sharing and machine counts |
| `purview_get_communication_compliance_service_settings` | Communication Compliance service ID, maintenance mode and CCS redirect flag |
| `purview_list_devices` | One native endpoint device page with platform, health and last seen time |
| `purview_search_activity_explorer` | First Activity Explorer page with activity, time, workload and platform |
| `purview_get_admin_audit_log_config` | Unified and admin audit log settings, retention age limit and log level |
| `purview_get_audit_status` | Tenant audit enabled status |
| `purview_get_compliance_posture` | Compliance Manager score and premium regulation count |
| `purview_get_tenant_context` | Tenant environment, organization ID, geo region and data center |
| `purview_get_tenant_posture` | Information protection, SharePoint, Endpoint DLP and Purview for AI settings |

List tools accept integer `page` (1–10) and `pageSize` (1–50). Collection getters use the service's current order and apply filters before slicing. Device reads send the requested page directly to the service. Activity Explorer requires integer `days` (1–30) and `pageSize` (1–50). All `purview_get_*` tools take `{}` and return one `items` object.

eDiscovery case administrators, role definitions, file plan authorities, categories, citations, reference IDs and subcategories, data connectors, administrative units, subscribed SKUs, directory roles, service announcement messages, Conditional Access policies, MCAS app connectors, Communication Compliance settings and notice templates, protection compliance policies, Insider Risk tags, SIT rule packages and device configuration policies also accept `limit` (1–50) with an optional zero-based `offset` (default 0) in place of `page` and `pageSize`. The sum of `offset` and `limit` cannot exceed 500. Only device configuration policies support the additional exact `identity` and `name` filters. These accept 1–160 UTF-16 code units each and apply before pagination.

Role definitions omit descriptions and permissions. File plan authorities, categories, citations, reference IDs and subcategories fall back to `UnrestrictedName` when both name and display name are blank. Citation URLs stay private. Each of these lists requires a nonblank ID or name on every row, including rows outside the requested page. Device health returns only the five aggregate counts. Invalid flags, malformed counts and error envelopes return `invalid_response`.

Notice templates, protection compliance policies and Insider Risk tags also require a nonblank ID or name on every row. Notice templates exclude subjects, bodies, HTML and email content. Timestamps must be complete ISO date-times and are returned in UTC. The notice template route requests up to 50 records, so pagination covers only the returned collection. Protection compliance policies omit workloads and comments. Insider Risk tags omit users and members.

Subscribed SKUs require an ID or SKU part number and omit service plans. Directory roles exclude descriptions. Conditional Access policies exclude conditions, assignments and controls. Service announcements require an ID or title and exclude bodies, details, tags and user views. Each announcement read requests 50 messages per Graph page and follows sparse or empty pages until the requested window is full, Graph runs out of pages or ten pages have been read. Announcement and policy timestamps are validated before conversion to UTC.

MCAS pagination covers the returned `data` array. An empty array with `hasNext: false` and `total: 0` returns `items: []` and `limitReached: false`. Connector status and app ID accept bounded strings, safe integers or booleans. Null or missing values return null. Malformed values, including objects and arrays, return `invalid_response`. Credentials and tenant tokens stay private. Each connector, directory role and Conditional Access policy needs a nonblank ID or name.

Communication Compliance summaries omit setting values and secondary keys. SIT summaries omit rule XML and serialized collections. A blank package name falls back to `RuleCollectionName`, so the built-in Microsoft Rule Package can appear with a null ID.

An empty Information Barriers `ResultData` array yields a null analytics flag. Insider Risk summaries omit tenant IDs, policies and indicator details. For a partial policy page, the summary uses the service's total only when `LastPage` is false and the total exceeds the number of returned records. Inconsistent paging metadata or a full 200-record page without a total or final-page flag returns `invalid_response`.

Compliance Manager counts every filter category and returns the first 50 in service order. Each entry has a `name` from a fixed set of labels and a `valueCount` when a values array is available. Unknown labels and unavailable counts are null. Filter values and tenant-defined labels stay private.

The DLP, records management and data connector summaries validate the original responses before returning counts and flags. An empty DLP alert report returns zero counts and null timestamps when no interval is supplied. Connector readiness flags default to false and the in-use job count defaults to zero when the corresponding fields are absent. Malformed singleton responses return `invalid_response`. These tools omit paths, printer names, domains, policy and rule details, file evidence, tenant and job names, license details and raw configuration.

Supply `policy` as 1–160 UTF-16 code units or `nameContains` as 1–100 characters. The name match is case-insensitive and literal. Alert severity accepts `Informational`, `Low`, `Medium` or `High`. Set `enabledOnly` to `true` to restrict results to enabled policies. Management roles accept `roleType` as 1–160 UTF-16 code units. Set `assignedOnly` to `true` to restrict Entra roles to assigned roles. Omit unused filters.

Compliance searches accept `case` as 1–160 characters. Compliance search actions accept `searchName` as 1–160 characters and `action` as one of `Preview`, `Export` or `Purge`. These values filter existing action records. Compliance cases accept `status` as 1–64 characters.

Compliance Manager accepts `regulationName`, `groupName` and `serviceName` as 1–160 UTF-16 code units and `actionStatus` as 1–64 UTF-16 code units. Management role assignments accept `role` as 1–160 UTF-16 code units. Each Compliance Manager read filters the first upstream window of up to 500 assessments or 1,000 improvement actions before applying MCP pagination. Improvement action summaries omit assignees. Management role assignment summaries omit assignees and assignment names and IDs.

Transport rules accept optional exact `state` and `mode` filters of 1–64 UTF-16 code units each. The getter applies these filters before MCP pagination.

Transport journaling reports only flags. An empty, null or `<>` destination means unconfigured. The NDR address and domains are omitted. Case administrator pages omit names of people, UPNs, email addresses and membership lists. A row identified only by a principal can have null `id`, `roleName` and `type`. Insider Risk aggregate counts measure entries in the returned arrays. They omit the entries themselves, including file, agent and user details. Missing variant limits are null.

Exact Data Match summaries omit schema XML and field definitions. eDiscovery role mapping summaries omit role group details and membership lists.

The audit and Communication Compliance overviews return flags and counts only. They exclude search jobs, users, policies and template content. Counts reflect the collections returned by the getters. OCR omits policy and scope details and allows null status fields. Connector and administrative unit rows require a visible ID or name and exclude descriptions, links and membership rules. Malformed responses fail with `invalid_response`, including invalid rows outside the requested page.

Tools return the same payload in `structuredContent` and JSON text. List and Activity Explorer payloads have an `items` array and `limitReached`. A full page sets `limitReached` to true. Insider Risk and Communication Compliance policy lists paginate within the first 200 and 25 source records respectively. Insider Risk signals more rows when the service total exceeds the number fetched. Communication Compliance signals more rows with a nonblank `@odata.nextLink`. Both return `upstreamTruncated` and set `limitReached` when the service reports additional rows, even for an empty local page beyond the fetched window. A full final page can have `limitReached` true and `upstreamTruncated` false. Activity Explorer and MCAS app connectors also set `limitReached` when the source reports another page, even if the returned page is short. Context, status and posture tools return an `items` object. A null field means the source omitted the value or returned an unsupported shape. Exchange retention policies count linked tags, and role assignment policies count assigned roles. Both counts include non-null collection entries, return zero for an empty collection or explicit null, and return null for an absent field or unsupported shape.

## Local setup

Use PowerShell 7.6 or later and Node 24.24.0 or later in the 24.x line, or Node 26.x. Build in place.

The bridge uses `pwsh` from `PATH` by default. Set `PURVIEW_MCP_PWSH` to an executable name or path to select a different PowerShell installation.

```sh
npm ci --ignore-scripts --prefix mcp
npm test --prefix mcp
npm audit --prefix mcp --omit=dev --audit-level=moderate
npm run test:installed --prefix mcp
```

`npm test` runs up to four test files in parallel. Each file gets an isolated process and its own temporary fixtures. Add real sibling scripts to [the fixture input list](tests/fixtures/module-inputs.json) when extending the fake module. Both fixture staging and PR selection use this list. Dispatch **Read-only MCP** to run both platforms independently of PR selection.

The installed smoke test builds from source by default. CI passes `--prebuilt` after `npm test` to exercise the same compiled files. Both paths install production dependencies in a clean temporary checkout and start fresh clients for the canonical path, directory alias and synthetic reads. All offline tests use unsigned startup or synthetic authentication.

When adding a tool, check its projection and failure handling with the real getter. Group recoverable failures and successful retries in the same host using [the HTTP tests](tests/http-errors.test.mjs) as examples. Test a disconnect in a fresh host for each distinct transport or session behavior. Add another denial case for a getter if it handles that error itself.

Use a trusted local MCP client and one dedicated operator with the least privileges needed. Configure the expected tenant and operator outside the checkout.

```json
{
  "mcpServers": {
    "purviewinternals-readonly": {
      "command": "node",
      "args": ["/absolute/path/to/PurviewInternals/mcp/dist/index.js"],
      "env": {
        "PURVIEW_MCP_AUTH": "software-passkey",
        "PURVIEW_MCP_TENANT_ID": "<expected tenant UUID>",
        "PURVIEW_MCP_OPERATOR": "<expected operator UPN>",
        "PURVIEW_MCP_PASSKEY_FILE": "/absolute/path/to/private.passkey"
      }
    }
  }
}
```

Keep the passkey in a private file. On Linux and macOS the bridge rejects group or other permissions. On Windows, restrict the ACL to the operator and required system access. To sign in interactively, set `PURVIEW_MCP_AUTH=browser` and omit the passkey path. The first valid read launches a private browser. Set `PURVIEW_MCP_AUTH=sso` to use the dedicated SSO browser profile without a passkey file. Both modes require the expected tenant ID and operator UPN. With `PURVIEW_MCP_AUTH` unset, the client can list all tools and reads return `not_connected`.

## Security and operation

The PowerShell host independently validates the request, authenticates the configured operator, checks session freshness, and requires verified account and resource tenant. It repeats identity verification when refresh or sign-in cookie changes invalidate it. A failed refresh, mismatched identity, or session change during a read blocks the result. HTTP 401 returns `not_connected`. HTTP 403 returns `access_denied`. Both disconnect and require a server restart. HTTP 404 returns `not_found` and preserves the session. These rules also apply to Graph continuation requests. A malformed result takes precedence over a captured 404 and returns `invalid_response`.

One persistent PowerShell child serializes up to eight outstanding requests. The first authenticated call gets up to 360 seconds including sign-in. Later calls get 60 seconds including queue time, except for `purview_list_dlp_sit_rule_packages` and `purview_list_compliance_search_actions`, which get 120 seconds. Set client timeouts above the applicable deadline. Queued cancellation removes that request. Active cancellation, timeout, or malformed child output ends the session. On supported shutdown paths the bridge terminates the child process tree and removes its temporary browser directory.

Each tool advertises strict schemas and read-only annotations. The server exposes a fixed set of read cmdlets. Its projections omit raw responses, browser state, authentication material and Activity Explorer continuation tokens. Treat portal-supplied text as untrusted evidence. Keep client approvals enabled for sensitive reads and consider where the client sends or retains MCP data.

Display strings are capped at 500 UTF-16 code units without splitting surrogate pairs. The PowerShell response line and complete JSON-RPC output frame each have a 256 KiB cap including the newline. PowerShell budgets for both structured content and the escaped JSON text copy, reserving 512 bytes for framing. Node checks the final frame including the client request ID. An oversized result returns `invalid_response` and the session remains available. Request a smaller page if a response exceeds the cap.

## Live qualification

Set the expected tenant UUID and operator UPN as above. Choose one sign-in method.

- For a software passkey, set `PURVIEW_MCP_AUTH=software-passkey` and configure the private passkey path.
- For SSO, use `Connect-PurviewPortalBySSO -Visible` under the same OS account to sign in to the default dedicated profile. Wait for the browser to close, then set `PURVIEW_MCP_AUTH=sso` and omit the passkey path. A regular browser profile or a custom `-ProfilePath` does not warm the default profile.

Run `npm run test:live --prefix mcp` for one run or `npm run test:live:twice --prefix mcp` for two consecutive runs. Each starts a new MCP server and PowerShell process. SSO reuses the same dedicated browser profile across both runs. The second run starts only if the first passes. The smoke reports tool names, sanitized statuses and counts. Workload availability and role assignments determine which reads succeed.
