# AVD operational queries

Use the full host pool ARM ID and [check access](#query-identities-and-limits) first.
Run inventory in Resource Graph Explorer, current-state checks in Bash with Azure CLI
and `jq`, and the remaining queries in Log Analytics. Replace placeholders, record UTC
times and [verify collection](monitoring-foundation.md#azure-runtime-acceptance) before
interpreting missing data. Save responses in a private directory outside the repository.

## Inventory and power state

1. Build the expected inventory from approved records for **every** Compute stack,
   including retained batches. Record stack and pool IDs, prefix, start, count and
   exact image. Include any external hosts with their owners.
2. Compare each batch's `sessionHostNames` and `sessionHostResourceIds` with managed
   resources, deployment operations and actual VMs, NICs, disks and extensions. Core
   supplies `resourceGroupComputeResourceId`. Failed batches can leave resources without outputs.
3. Scope ARG to both VM and pool subscriptions. Use the full pool ID without a trailing
   slash in both filters. The VM side selects the reserved `avdHostPoolResourceId`
   tag in the specified group. Adjust scope for approved external hosts. The registration
   side selects all indexed children of the pool.

```kusto
Resources
| where type =~ 'microsoft.compute/virtualmachines'
| where subscriptionId =~ '<compute-subscription-id>'
| where resourceGroup in~ ('<core-owned-compute-rg>')
| where tostring(tags.avdHostPoolResourceId) =~ '<host-pool-arm-id>'
| project VmResourceId = tolower(id), VmName = name,
          VmInstanceId = tolower(tostring(properties.vmId)),
          PowerState = tostring(properties.extended.instanceView.powerState.code), VmTags = tags
| join kind=fullouter (
    DesktopVirtualizationResources
    | where type =~ 'microsoft.desktopvirtualization/hostpools/sessionhosts'
    | where tolower(id) startswith strcat(tolower('<host-pool-arm-id>'), '/sessionhosts/')
    | project RegisteredVmResourceId = tolower(tostring(properties.resourceId)),
              RegisteredVmInstanceId = tolower(tostring(properties.virtualMachineId)),
              SessionHostId = id, BrokerStatus = tostring(properties.status)
) on $left.VmResourceId == $right.RegisteredVmResourceId
| extend Reconciliation = case(
    isempty(SessionHostId), 'VM only',
    isempty(RegisteredVmResourceId), 'Registration without VM resource ID',
    isempty(VmResourceId), 'Registration only',
    isempty(VmInstanceId) or isempty(RegisteredVmInstanceId), 'VM generation unconfirmed',
    VmInstanceId != RegisteredVmInstanceId, 'VM generation mismatch',
    'Matched')
| project VmResourceId, RegisteredVmResourceId, VmName, SessionHostId, Reconciliation,
          PowerState, BrokerStatus, VmInstanceId, RegisteredVmInstanceId, VmTags
```

Compare results against expected IDs **and** the unfiltered VM inventory in the
approved groups. Check missing or incorrect tags and duplicate registrations.
Compare ARM IDs case-insensitively and instance GUIDs to detect replacement at the
same ID. Confirm uncertain power states with instance view.

| Observation | Investigate |
| --- | --- |
| VM only | Pending or failed registration, including partial batches |
| Registration only | Missing tag, inaccessible or retired VM, scope or indexing delay |
| Missing ID or generation mismatch | Check current registration and VM identity before counting capacity |
| Expected host absent from both sides | Check provisioning and visibility. Treat incomplete or empty snapshots as unknown. |

Reconcile stale registrations and recovery assets through the [owning stack and service owners](core-redeployment.md#rollback-and-explicit-retirement).
[ARG resource tables](https://learn.microsoft.com/azure/governance/resource-graph/reference/supported-tables-resources) · [ARG power state example](https://learn.microsoft.com/azure/governance/resource-graph/samples/advanced#count-virtual-machines-by-power-state)

## Broker heartbeat, capacity and current maintenance

Run these GETs with read access in an authenticated Azure CLI session. Use public-cloud ARM IDs, and repeat
any list request using each returned `nextLink` verbatim until it is absent. A 403, 404 or
incomplete response is an investigation outcome. A successful empty host list paired with
an approved nonempty inventory is a missing-registration condition. Capture all responses
within a short interval and recheck transitions before treating them as incidents.

```bash
arm=https://management.azure.com
api=2024-04-03
pool='<host-pool-arm-id>'
plan='<assigned-scaling-plan-arm-id>'   # Skip the plan GET if there is no plan.
vm='<vm-arm-id>'                       # Use the VM matched to the registration.
host='<session-host-fqdn>'             # Use the child name from the session host response.

az rest --method get --url "${arm}${pool}?api-version=${api}" \
  --query 'properties.{poolType:hostPoolType,maxSessions:maxSessionLimit}'
az rest --method get --url "${arm}${pool}/sessionHosts?api-version=${api}" -o json > session-host-page.json
az rest --method get --url "${arm}${pool}/sessionHosts/${host}/userSessions?api-version=${api}" -o json
az rest --method get --url "${arm}${vm}/instanceView?api-version=2024-07-01" \
  --query "statuses[?starts_with(code, 'PowerState/')].code"
az rest --method get --url "${arm}${plan}?api-version=${api}" \
  --query 'properties.{tagKey:exclusionTag,pools:hostPoolReferences}' -o json > scaling-plan.json
az rest --method get --url "${arm}${vm}?api-version=2024-07-01" -o json > vm.json
```

Check each command succeeded before using its output. Save each additional page
separately and run the projection on every page. It flags stale or missing timestamps and
calculates **candidate free slots per host** for a pooled host pool. Set the example inputs
from the pool GET and your approved freshness objective. Set a limit of zero for personal
pools and check per-user assignment, session, Start VM on Connect and availability for those
pools separately. The projection uses `properties.sessions` as the service-reported
occupancy. Check its meaning against the user-session list, including `Disconnected` sessions
that can reconnect, before using the slot calculation as a health signal.

```bash
jq --argjson maxAgeSeconds 900 --argjson pooledLimit 10 '
  .value[] | .properties as $p
  | ($p.lastHeartBeat | try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) catch null) as $beat
  | (if ($p.lastHeartBeat // "") == "" then "Missing"
     elif $beat == null or $beat > now then "Unknown"
     elif (now - $beat) > $maxAgeSeconds then "Stale"
     else "Fresh" end) as $heartbeat
  | {registrationId: .id, vmResourceId: $p.resourceId, vmInstanceId: $p.virtualMachineId,
     brokerStatus: $p.status, brokerHeartbeat: $heartbeat, lastBrokerHeartbeat: $p.lastHeartBeat,
     admitsNewSessions: $p.allowNewSession, sessions: $p.sessions, updateState: $p.updateState,
     candidateFreeSlots: (if $heartbeat != "Fresh" or $pooledLimit <= 0
                              or ($p.sessions | type) != "number"
                              or ($p.allowNewSession | type) != "boolean"
                              or ($p.status // "") == "" then null
                           elif $p.status != "Available" or $p.allowNewSession == false then 0
                           else ([$pooledLimit - $p.sessions, 0] | max) end)}
' session-host-page.json
```

- A current broker heartbeat comes from the session-host GET. `statusTimestamp` records a
  broker state change, and `WVDAgentHealthStatus` carries historical health observations.
  Neither ARM VM power nor AMA `Heartbeat` can establish broker connectivity. Treat Missing
  or Unknown timestamps as unknown health. Separate hosts intentionally deallocated
  by schedule or maintenance from running hosts expected to be online, and allow for startup
  and registration grace. [Session host status and health checks](https://learn.microsoft.com/azure/virtual-desktop/session-host-status-health-checks)
- For **available hosts** count distinct, matched, running hosts with a fresh broker heartbeat
  and `Available` status. For **admissible hosts** also require `allowNewSession == true` and
  positive free slots. Sum only verified hosts, once per VM instance. A full host can still be
  Available. Review approved drains, reconnects and health warnings such as `NeedsAssistance`
  separately. Report unresolved evidence as Unknown alongside the verified capacity, and show
  zero only for a complete inventory that has no qualifying capacity. Deallocated hosts may
  supply future capacity under Start VM on Connect or autoscale.
- Confirm `properties.hostPoolReferences` contains the target pool and whether autoscale is
  enabled for it. Use the tag-key check below for the matched VM. Repeat for each
  VM and compare exclusions and `allowNewSession == false` across dated observations
  and against the change record and its expiry. Exclusion stops autoscale management
  and can coexist with a host that admits connections. Use the historical query below to
  review repeat drain observations.
  [Autoscale exclusion behavior](https://learn.microsoft.com/azure/virtual-desktop/autoscale-scenarios#scenario-4-how-do-exclusion-tags-work)
- Compare `updateState == "Failed"`, `lastUpdateTime` and `updateErrorMessage` with the agent
  query below. Check the scheduled window and whether the VM was running. A host that
  missed a window while powered off needs follow-up in its next applicable window.
  [Session-host REST schema](https://learn.microsoft.com/rest/api/desktopvirtualization/session-hosts/list?view=rest-desktopvirtualization-2024-04-03) · [User sessions REST schema](https://learn.microsoft.com/rest/api/desktopvirtualization/user-sessions/list?view=rest-desktopvirtualization-2024-04-03) · [Host pool REST schema](https://learn.microsoft.com/rest/api/desktopvirtualization/host-pools/get?view=rest-desktopvirtualization-2024-04-03) · [Scaling plan REST schema](https://learn.microsoft.com/rest/api/desktopvirtualization/scaling-plans/get?view=rest-desktopvirtualization-2024-04-03)

For a confirmed plan assignment, compare the nonblank plan exclusion tag with the VM's
tag keys. An empty tag value still counts. This `jq` comparison uses exact casing.
Check the returned keys for case differences before ruling out an exclusion.

```bash
jq --slurpfile plan scaling-plan.json '
  ($plan[0].tagKey // "") as $key
  | {vmResourceId: .id, exclusionTag: $key,
     hasExclusionTag: ($key != "" and ((.tags // {}) | has($key)))}
' vm.json
```

## Pooled autoscale failures

Run in the workspace receiving the host pool's diagnostic logs. Set an appropriate lookback
and confirm evaluation traffic with the normal, unfiltered table first. The filter keeps
failed and partially failed evaluations. Error details are optional and can yield multiple
rows per evaluation. Count distinct `EvaluationId` values per pool. Check
`ExcludedSessionHostCount` on successful evaluations too. The count cannot identify
individual excluded VMs.

```kusto
let Pool = '<host-pool-arm-id>';
let Lookback = 24h;
WVDAutoscaleEvaluationPooled
| where TimeGenerated > ago(Lookback) and _ResourceId =~ Pool
| where ResultType !~ 'Succeeded'
| project EvaluationTime = TimeGenerated, EvaluationId = CorrelationId, ResultType,
          ScalingPlanResourceId, ConfigScheduleName, ConfigSchedulePhase,
          ExcludedSessionHostCount, ScalingReasonMessage
| join kind=leftouter (
    WVDErrors
    | where TimeGenerated > ago(Lookback + 1h) and _ResourceId =~ Pool
    | project EvaluationId = CorrelationId, ErrorTime = TimeGenerated, Code,
              Message, ServiceError
) on EvaluationId
| project-away EvaluationId1
| order by EvaluationTime desc
```

If `WVDErrors` has yet to materialize, run the evaluation side alone. If the pool has a
known active scaling plan and there are no evaluation rows, check the host pool diagnostic
category, destination and latency. Empty failure output with observed successful evaluations
means no failure was observed in the interval. For externally managed Personal Autoscale,
check the plan owner's Storage or Event Hubs export separately. [Autoscale Insights and example queries](https://learn.microsoft.com/azure/virtual-desktop/autoscale-monitor-operations-insights#queries-for-autoscale-data-in-log-analytics) · [WVDErrors schema](https://learn.microsoft.com/azure/azure-monitor/reference/tables/wvderrors)

## Agent updates and persistent drain

Compare the latest observed state with prior failure and drain observations in the window.
The query keys by session-host ARM path where it is present and falls back to the reported
host name. Compare to current REST registration and VM incarnation before interpreting a
long history that straddles a replacement. Confirm the observed `UpgradeState` values
against the REST state and actual update events. A past failure followed by a verified
success records recovery. An empty failure set outside an update window is expected.

```kusto
let Pool = '<host-pool-arm-id>';
let Lookback = 7d;
WVDAgentHealthStatus
| where _ResourceId =~ Pool and TimeGenerated > ago(Lookback)
| extend Host = tolower(iff(isempty(SessionHostResourceId), SessionHostName, SessionHostResourceId))
| where isnotempty(Host)
| extend AdmitsNewSessions = tobool(AllowNewSessions)
| summarize arg_max(TimeGenerated, SessionHostName, AllowNewSessions,
                    AgentVersion, UpgradeState, UpgradeErrorMsg, LastUpgradeTimeStamp),
            LastFailedUpgrade = maxif(LastUpgradeTimeStamp, UpgradeState =~ 'Failed'),
            FailureObservations = countif(UpgradeState =~ 'Failed'),
            FirstDrainObservation = minif(TimeGenerated, AdmitsNewSessions == false),
            LastDrainObservation = maxif(TimeGenerated, AdmitsNewSessions == false),
            LastAdmittingObservation = maxif(TimeGenerated, AdmitsNewSessions == true),
            Observations = count() by Host
| order by TimeGenerated desc
```

A current REST drain flag with repeated drained observations spanning the review window,
no later admitting observation and an expired or absent maintenance record is a candidate
for persistent drain investigation. Confirm continuity from multiple snapshots or change
evidence. Sparse records leave gaps, and repeated log rows can describe one update. Confirm
the latest time, error and version rather than using observation count as a retry count.
[Agent diagnostics](https://learn.microsoft.com/azure/virtual-desktop/agent-updates-diagnostics) · [WVDAgentHealthStatus schema](https://learn.microsoft.com/azure/azure-monitor/reference/tables/wvdagenthealthstatus)

## Missing guest and platform telemetry

Run this workspace-local query separately at each configured destination. Populate the
expected pairs with full IDs from inventory and the tables that should receive data there.
Include VM IDs for running hosts beyond startup grace. The example uses representative
host-pool and dependency streams. Add workspace feeds, AVD errors, registration events and
other expected streams when exercising those operations. Use one window appropriate to the
activity under test, and scope the Logs time picker over that window.

```kusto
let Lookback = 2h;
let Expected = datatable(ResourceId:string, SignalTable:string)
[
    '<running-vm-arm-id>', 'Heartbeat',
    '<running-vm-arm-id>', 'Perf',
    '<running-vm-arm-id>', 'Event',
    '<host-pool-arm-id>', 'WVDAgentHealthStatus',
    '<host-pool-arm-id>', 'WVDConnections',
    '<host-pool-arm-id>', 'WVDCheckpoints',
    '<pooled-host-pool-arm-id>', 'WVDAutoscaleEvaluationPooled',
    '<storage-account-arm-id>/fileServices/default', 'StorageFileLogs',
    '<core-key-vault-arm-id>', 'AZKVAuditLogs'
]
| extend ResourceId = tolower(ResourceId);
let Observed =
    union isfuzzy=true withsource=SourceTable
        (datatable(_ResourceId:string, TimeGenerated:datetime)[]),
        Heartbeat, Perf, Event, WVDAgentHealthStatus, WVDConnections, WVDCheckpoints,
        WVDAutoscaleEvaluationPooled, StorageFileLogs, AZKVAuditLogs
    | where TimeGenerated > ago(Lookback)
    | extend ResourceId = tolower(_ResourceId),
             SignalTable = tostring(split(SourceTable, '.')[-1])
    | where ResourceId in (Expected | project ResourceId)
    | summarize Rows = count(), LastSeen = max(TimeGenerated) by ResourceId, SignalTable;
Expected
| join kind=leftouter Observed on ResourceId, SignalTable
| project ResourceId, SignalTable, Rows = coalesce(Rows, 0L), LastSeen
| order by ResourceId asc, SignalTable asc
```

Read query warnings. The empty branch lets unresolved table names yield an investigative
zero instead of a compilation failure when other monitoring tables have yet to appear.
Check table availability, permissions, workspace/table mode and destination, ingestion
delay and whether activity was expected before interpreting zero. Platform settings using
legacy Azure Diagnostics mode can require `AzureDiagnostics` filtered by resource ID and
`Category` instead. For FSLogix, verify the observed file-service resource ID against the
account and expected share. For VNet and NSG, inspect supported categories and the actual
destination and table for each emitted event. To distinguish an AMA heartbeat from other
agents, inspect the sender columns and agree the expected AMA signature in your tenant,
then check concrete `Perf` counters and `Event` channels. [Heartbeat](https://learn.microsoft.com/azure/azure-monitor/reference/tables/heartbeat) · [Perf](https://learn.microsoft.com/azure/azure-monitor/reference/tables/perf) · [Event](https://learn.microsoft.com/azure/azure-monitor/reference/tables/event) · [StorageFileLogs](https://learn.microsoft.com/azure/azure-monitor/reference/tables/storagefilelogs) · [AZKVAuditLogs](https://learn.microsoft.com/azure/azure-monitor/reference/tables/azkvauditlogs)

## Query identities and limits

- ARG returns the resources visible to the caller's ARM read permissions, can lag live ARM
  state, and has result and operator limits. Scope and page results, and verify any incomplete
  list with the service API. When the query includes a join and cannot be paged, partition by
  deployment scope or query both sides separately with their native IDs. Request ARM read
  access on the Compute groups and AVD metadata scopes (including host, user-session and
  scaling-plan reads). Desktop Virtualization Reader and Compute Reader access can be
  scoped independently. [ARG permissions](https://learn.microsoft.com/azure/governance/resource-graph/overview#permissions-in-azure-resource-graph) · [ARG query limits](https://learn.microsoft.com/azure/governance/resource-graph/concepts/work-with-data)
- Logs queries need access to the actual workspace(s) and tables or equivalent
  resource-context permissions. For Insights, Microsoft specifies Desktop Virtualization
  Reader and Log Analytics Reader at the appropriate scopes. In split ALZ destinations,
  investigate guest and platform data in their owning workspaces, or use explicit
  `workspace()` references where permitted. [Cross-workspace queries](https://learn.microsoft.com/azure/azure-monitor/logs/cross-workspace-query)
- Logs KQL cannot call live AVD or Compute REST. The preview `arg()` path can read only the
  supported indexed subset, has a 1,000-row ARG limit and cross-service operator restrictions.
  Use paginated service responses for current state. [Cross-service queries](https://learn.microsoft.com/azure/azure-monitor/logs/azure-monitor-data-explorer-proxy#query-data-in-azure-resource-graph-by-using-arg-preview)
