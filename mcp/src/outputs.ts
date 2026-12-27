import { z } from "zod";

// Match PowerShell's UTF-16 length check while keeping the advertised maxLength.
const text = z.string().max(500).refine((value) => value.length <= 500).nullable();
const nonblank = text.unwrap().refine(value => value.trim().length > 0);
const adminMetadata = nonblank.refine(value => {
    // Match Test-AdminAddress in the bridge, including its decoding bound.
    let decoded = value;
    for (let depth = 0; /%[0-9a-f]{2}/i.test(decoded); depth++) {
        if (depth >= 4) return false;
        try { decoded = decodeURIComponent(decoded); } catch { return false; }
    }
    if (/[@\uFF20\uFE6B]/u.test(decoded)) return false;
    if (!/^[\[{]/.test(value.trimStart())) return true;
    try { JSON.parse(value.trim()); return false; } catch { return true; }
}).nullable();
const flag = z.boolean().nullable();
const requiredCount = z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const count = requiredCount.nullable();
const timestamp = z.iso.datetime({ offset: true }).max(40).nullable();
const settingTime = timestamp.refine(value => value === null || /(?:Z|[+-](?:(?:0\d|1[0-3]):[0-5]\d|14:00))$/.test(value));
const filterLabel = z.enum(["regulation", "service", "group", "status", "assessment", "actionStatus", "category"]);
const named = { id: text, name: text };
const identity = { id: nonblank.nullable(), name: nonblank.nullable() };
const hasIdentity = (item: { id: string | null, name: string | null }) => item.id !== null || item.name !== null;
const connectorScalar = z.union([nonblank.refine(value => {
    if (!value.trimStart().startsWith("[")) return true;
    try { return !Array.isArray(JSON.parse(value.trim())); } catch { return true; }
}), z.int(), z.boolean()]).nullable();
const filePlan = z.strictObject({ ...identity, readOnly: flag, propertyType: text });
const policy = { ...named, mode: text, enabled: flag };
const rule = z.strictObject({ ...policy, policy: text });
const page = <T extends z.ZodType>(item: T) =>
    z.strictObject({ items: z.array(item).max(50), limitReached: z.boolean() });
const policyWindow = <T extends z.ZodType>(item: T) =>
    page(item).extend({ upstreamTruncated: z.boolean() });
const summary = <T extends z.ZodRawShape>(shape: T) =>
    z.strictObject({ items: z.strictObject(shape) });

export const outputs = {
    list_sensitivity_labels: page(z.strictObject({ ...named, priority: count })),
    list_sensitivity_label_policies: page(z.strictObject(policy)),
    list_auto_sensitivity_label_policies: page(z.strictObject(policy)),
    list_auto_sensitivity_label_rules: page(rule),
    list_retention_labels: page(z.strictObject({ ...named, retentionDays: count })),
    list_retention_policies: page(z.strictObject(policy)),
    list_exchange_retention_policies: page(z.strictObject({ ...named, isDefault: flag, tagCount: count })),
    list_exchange_retention_tags: page(z.strictObject({
        ...named, type: text, retentionAction: text, ageLimitForRetention: text, retentionEnabled: flag,
    })),
    list_journal_rules: page(z.strictObject({ ...named, journalEmailAddress: text, scope: text, enabled: flag })),
    list_management_roles: page(z.strictObject({ ...named, roleType: text, description: text })),
    list_retention_label_policies: page(z.strictObject(policy)),
    list_retention_rules: page(rule),
    list_app_retention_policies: page(z.strictObject(policy)),
    list_app_retention_rules: page(rule),
    list_hold_compliance_policies: page(z.strictObject(policy)),
    list_supervisory_review_policies: page(z.strictObject(policy)),
    list_supervisory_review_rules: page(rule.extend({ state: text })),
    list_retention_events: page(z.strictObject({ ...named, eventType: text, eventStatus: text, created: text })),
    list_file_plan_departments: page(z.strictObject({ ...named, description: text })),
    list_role_definitions: page(z.strictObject({
        ...identity, roleType: text, isEnabled: z.boolean(), isBuiltIn: z.boolean(), isCustom: z.boolean(),
    }).refine(hasIdentity)),
    list_file_plan_authorities: page(filePlan.refine(hasIdentity)),
    list_file_plan_categories: page(filePlan.refine(hasIdentity)),
    list_file_plan_citations: page(filePlan.extend({ jurisdiction: text }).refine(hasIdentity)),
    list_file_plan_reference_ids: page(filePlan.refine(hasIdentity)),
    list_file_plan_subcategories: page(filePlan.refine(hasIdentity)),
    list_communication_compliance_notice_templates: page(z.strictObject({
        ...identity, createdDateTime: settingTime, lastModifiedDateTime: settingTime,
    }).refine(hasIdentity)),
    list_protection_compliance_policies: page(z.strictObject({ ...identity, mode: text, enabled: flag }).refine(hasIdentity)),
    list_insider_risk_tags: page(z.strictObject({ ...identity, tagType: text, category: text }).refine(hasIdentity)),
    get_device_health: summary({
        updatedLast1DayCount: requiredCount, last1DayCount: requiredCount, last3DayCount: requiredCount,
        last7DayCount: requiredCount, last30DayCount: requiredCount,
    }),
    list_entra_roles: page(z.strictObject({
        id: text, displayName: text, templateId: text, isAssigned: flag, memberCount: count, description: text,
    })),
    list_role_groups: page(z.strictObject({ ...named, isBuiltIn: flag, isEnabled: flag, roleCount: count })),
    list_dlp_keyword_dictionaries: page(z.strictObject({ ...named, description: text })),
    list_dlp_policies: page(z.strictObject(policy)),
    list_dlp_rules: page(rule),
    list_sensitive_information_types: page(z.strictObject({ ...named, publisher: text })),
    list_alert_policies: page(z.strictObject({ ...policy, severity: text, workload: text })),
    list_adaptive_scopes: page(z.strictObject({ ...named, locationType: text })),
    list_insider_risk_policies: policyWindow(z.strictObject(policy)),
    list_insider_risk_indicator_profiles: page(z.strictObject(named)),
    list_information_barrier_policies: page(z.strictObject({ ...policy, state: text })),
    list_information_barrier_segments: page(z.strictObject({ ...named, state: text })),
    list_trainable_classifiers: page(z.strictObject({ ...named, type: text })),
    list_communication_compliance_policies: policyWindow(z.strictObject({ ...named, state: text })),
    list_ediscovery_cases: page(z.strictObject({ ...named, status: text })),
    list_audit_log_retention_policies: page(z.strictObject({ ...named, retentionDuration: text, priority: count, enabled: flag })),
    list_compliance_searches: page(z.strictObject({ ...named, status: text, caseName: text, createdTime: text })),
    list_compliance_search_actions: page(z.strictObject({ ...named, searchName: text, action: text, status: text, createdTime: text })),
    list_compliance_cases: page(z.strictObject({ ...named, status: text, caseType: text, createdTime: text })),
    list_compliance_manager_assessments: page(z.strictObject({
        name: text, groupName: text, groupId: text, productName: text, regulationName: text, regulationId: text, templateId: text,
    })),
    list_compliance_manager_improvement_actions: page(z.strictObject({
        id: text, title: text, serviceName: text, actionStatus: text, score: z.number().nullable(), maxScore: z.number().nullable(),
    })),
    list_management_role_assignments: page(z.strictObject({
        role: text, roleAssigneeType: text, assignmentMethod: text, enabled: flag,
    })),
    list_role_assignment_policies: page(z.strictObject({ ...named, isDefault: flag, description: text, assignedRoleCount: count })),
    list_case_hold_rules: page(z.strictObject({ ...named, policy: text, disabled: flag, enabled: flag })),
    list_transport_rules: page(z.strictObject({
        ...named, state: text, mode: text, priority: z.number().nullable(), description: text,
    })),
    list_accepted_domains: page(z.strictObject({ ...named, domainName: text, domainType: text, default: flag })),
    list_insider_risk_policy_scoring_defaults: page(z.strictObject({
        scenario: text, triggerGroupingCategoryCount: count, indicatorGroupingCategoryCount: count,
        extensibleIndicatorGroupingCategoryCount: count, extensibleTriggerGroupingCategoryCount: count,
    })),
    get_insider_risk_onboarding_checklist: summary({
        id: text, version: count, assignRolesToTeamStatus: text, reviewUsersStatus: text, completed: flag,
    }),
    get_data_security_overview: summary({
        cloudCount: count, totalNotProtectedItemCount: count, fullyScannedWorkloadCount: count,
        sensitiveInformationTypeWorkloadCount: count,
    }),
    list_inbound_connectors: page(z.strictObject({
        ...named, connectorType: text, enabled: flag, requireTls: flag, comment: text,
    })),
    list_outbound_connectors: page(z.strictObject({
        ...named, connectorType: text, enabled: flag, tlsSettings: text, useMxRecord: flag, comment: text,
    })),
    list_remote_domains: page(z.strictObject({
        ...named, domainName: text, autoForwardEnabled: flag, autoReplyEnabled: flag,
    })),
    list_device_tenant_policies: page(z.strictObject({ ...policy, comment: text })),
    list_device_configuration_policies: page(z.strictObject(policy).refine(item => !!(item.id?.trim() || item.name?.trim()))),
    list_communication_compliance_settings: page(z.strictObject({
        settingType: nonblank, id: text, createdDateTime: settingTime, lastModifiedDateTime: settingTime,
    })),
    list_dlp_sit_rule_packages: page(z.strictObject({
        id: nonblank.nullable(), name: nonblank.nullable(), isDefault: flag, version: text, publisher: text, rulePackId: text,
    }).refine(item => item.id !== null || item.name !== null)),
    get_information_barrier_analytics_settings: summary({
        riskSpotlightingAnalyticsEnabled: flag, description: nonblank,
    }),
    get_compliance_manager_tenant_filters: summary({
        filterCategoryCount: requiredCount,
        categories: z.array(z.strictObject({ name: filterLabel.nullable(), valueCount: count })).max(50),
    }),
    get_insider_risk_settings: summary({
        policyCount: requiredCount, customIndicatorCount: requiredCount, isComplianceOnboarded: z.boolean(),
        isMdatpOnboarded: z.boolean(), isMcasEnabled: z.boolean(), isComplianceAlertsSharing: z.boolean(),
        supportedMachineCount: requiredCount,
    }),
    get_audit_overview: summary({
        auditEnabled: z.boolean(), unifiedAuditLogEnabled: z.boolean(), searchTotalCount: requiredCount, searchHasMorePages: z.boolean(),
    }),
    get_communication_compliance_overview: summary({
        isMaintenanceMode: z.boolean(), shouldRedirectToCcs: z.boolean(), policyCount: requiredCount,
        systemPolicyCount: requiredCount, customPolicyCount: requiredCount, noticeTemplateCount: requiredCount, settingCount: requiredCount,
    }),
    list_data_connectors: page(z.strictObject({
        id: nonblank.nullable(), name: nonblank.nullable(), category: text, publisher: text, isBuiltIn: z.boolean(), isInPreview: z.boolean(),
    }).refine(item => item.id !== null || item.name !== null)),
    list_subscribed_skus: page(z.strictObject({
        id: identity.id, skuId: text, skuPartNumber: nonblank.nullable(), capabilityStatus: text,
        consumedUnits: count, prepaidEnabledUnits: count, appliesTo: text,
    }).refine(item => item.id !== null || item.skuPartNumber !== null)),
    list_directory_roles: page(z.strictObject({ ...identity, roleTemplateId: text }).refine(hasIdentity)),
    list_service_announcement_messages: page(z.strictObject({
        id: identity.id, title: nonblank.nullable(), category: text, severity: text, isMajorChange: flag,
        startDateTime: settingTime, lastModifiedDateTime: settingTime,
    }).refine(item => item.id !== null || item.title !== null)),
    list_conditional_access_policies: page(z.strictObject({
        ...identity, state: text, createdDateTime: settingTime, modifiedDateTime: settingTime,
    }).refine(hasIdentity)),
    list_mcas_app_connectors: page(z.strictObject({
        ...identity, status: connectorScalar, appId: connectorScalar,
    }).refine(hasIdentity)),
    list_administrative_units: page(z.strictObject({
        id: nonblank.nullable(), name: nonblank.nullable(), membershipType: text, visibility: text, isMemberManagementRestricted: z.boolean(),
    }).refine(item => item.id !== null || item.name !== null)),
    get_ocr_settings: summary({
        mode: nonblank, isEnabled: z.boolean(), isUsageBlocked: z.boolean(),
        estimationState: text, distributionStatus: text, distributionSyncStatus: text,
    }),
    get_dlp_settings: summary({
        applicationGroupCount: requiredCount, printerGroupCount: requiredCount,
        fileExtensionGroupCount: requiredCount, removableMediaGroupCount: requiredCount,
        advancedClassificationEnabled: flag, auditFileActivityEnabled: flag,
        bandwidthLimitEnabled: flag, dailyBandwidthLimitInMb: count,
    }),
    get_records_management_settings: summary({
        enableRecordVersioning: z.boolean(), allowDeletionOnSharePoint: z.boolean(),
        allowDeletionOnOneDrive: z.boolean(), allowEditingRecordProperties: z.boolean(),
    }),
    get_dlp_alert_insights: summary({
        startTime: timestamp, endTime: timestamp, policyCount: requiredCount,
        ruleCount: requiredCount, totalAlertsGenerated: requiredCount,
    }),
    get_data_connector_status: summary({
        hasValidLicense: z.boolean(), canUseConnectorService: z.boolean(), hasStorageAccount: z.boolean(),
        isReady: z.boolean(), inUseJobCount: requiredCount,
    }),
    get_organization_config: summary({
        name: text, displayName: text, auditDisabled: flag, oauth2ClientProfileEnabled: flag,
        mailTipsAllTipsEnabled: flag, defaultPublicFolderAgeLimit: text,
    }),
    list_compliance_manager_regulation_templates: page(z.strictObject({
        ...named, category: text, certification: text, isPremium: flag,
    })),
    list_dlp_edm_schemas: page(z.strictObject({
        ...named, description: text, dataStoreName: text, created: text, modified: text,
    })),
    get_transport_journaling_config: summary({ voicemailJournalingEnabled: flag, journalingReportNdrToConfigured: z.boolean() }),
    list_ediscovery_case_admins: page(z.strictObject({ id: adminMetadata, roleName: adminMetadata, type: adminMetadata })),
    get_insider_risk_activity_aggregates: summary({ aggregateCount: requiredCount }),
    get_insider_risk_agent_risk_aggregates: summary({ aggregateCount: requiredCount }),
    get_insider_risk_indicator_limits: summary({ variantOverallLimit: count, variantPerIndicatorLimit: count }),
    list_ediscovery_role_mappings: page(z.strictObject({
        id: text, displayName: text, roleName: text, roleType: text, roleGroupCount: count,
    })),
    get_insider_risk_tenant_status: summary({
        isComplianceOnboarded: flag, isMdatpOnboarded: flag, complianceAlertsSharing: flag,
        supportedMachinesCount: count, totalMachinesCount: count,
    }),
    get_communication_compliance_service_settings: summary({
        id: text, isMaintenanceMode: flag, shouldRedirectToCcs: flag,
    }),
    list_devices: page(z.strictObject({ ...named, osPlatform: text, healthStatus: text, lastSeen: text })),
    search_activity_explorer: page(z.strictObject({ activity: text, happened: text, workload: text, platform: text })),
    get_admin_audit_log_config: summary({
        unifiedAuditLogIngestionEnabled: flag, adminAuditLogEnabled: flag, adminAuditLogAgeLimit: text, logLevel: text,
    }),
    get_audit_status: summary({ enabled: z.boolean() }),
    get_compliance_posture: summary({
        scorePercentage: z.number().min(0).max(100).nullable(),
        premiumRegulationCount: count,
    }),
    get_tenant_context: summary({ environmentName: text, orgId: text, geoRegion: text, dataCenter: text }),
    get_tenant_posture: summary({
        informationProtectionEnabled: flag,
        sharePointAipEnabled: flag,
        sharePointPdfLabelingEnabled: flag,
        endpointDlpMachineCount: count,
        endpointDlpLogCollectionEnabled: flag,
        purviewForAiEnabled: flag,
    }),
};

export type Operation = keyof typeof outputs;
