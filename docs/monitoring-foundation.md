# Verify AVD monitoring

Start with the [Core monitoring configuration](../infra/README.md#monitoring-configuration)
and the deployed `logAnalyticsWorkspaceResourceId` and `dataCollectionRuleResourceId`.
Check platform and guest collection independently. Use the [operational queries](avd-operational-queries.md)
in each actual destination.

## Identify the owner and destination

| Profile | Log Analytics workspace | Resource diagnostics and guest collection |
| --- | --- | --- |
| `dev`, `dev-*`, `prod-*` | Core creates the workspace in AVD Control | Core diagnostics and Windows DCR, Compute agent and associations |
| `brownfield` | Existing workspace, managed externally | Same collection as above, check for competing settings |
| `alz-*` | Platform choice | Core disables all three monitoring switches. Compute supplies an empty DCR ID. Confirm external coverage. |

- Core can reference an existing workspace by full ID. The owner controls retention and
  daily quota. A Core DCR and its destination must share the workload region, including
  when the workspace is in another subscription.
- [Compute](../compute/README.md#corecompute-consistency) requires an explicit DCR ID or
  empty string. A supplied DCR must be in the deployment subscription and workload region.
  The [VM module](../compute/modules/session-hosts.bicep) enables Azure Monitor Agent (AMA)
  and requests one `avd-insights-dcra` per VM. Empty skips both. Verify the platform
  route if collection is delegated.
- Core updates leave VM collection resources to their Compute owners. When retiring
  a batch, preserve the shared DCR and workspace for other batches.

## Check permissions and dependencies

Grant the responsible deployment or policy identity rights to write diagnostics on
the sources and use the destination workspace. Core needs write access for the workspace
and DCR it creates. Compute needs DCR read access and VM extension and association
write permissions. Verify the VM's system-assigned identity and Azure Monitor connectivity.

For [AVD Insights](https://learn.microsoft.com/azure/virtual-desktop/insights), scope Desktop
Virtualization Reader and Log Analytics Reader to the relevant resources and workspaces.
For inventory and split destinations, check [query access](avd-operational-queries.md#query-identities-and-limits).
Platform owners supply policy assignments, identities, permissions and remediation.

## Platform telemetry

When `deployDiagnosticSettings` is enabled, inspect the following sources that Core
deploys. Confirm categories, destination ID and table mode on the resource itself.

| Source | Expected signal or limitation |
| --- | --- |
| Host pool, AVD workspace and desktop application group | `avd-insights` requests `allLogs`. Look for connections, errors, checkpoints, registration, agent health, management and workspace feeds as applicable. |
| Pooled Autoscale | Query `WVDAutoscaleEvaluationPooled` from **host pool** diagnostics. The scaling plan also targets Log Analytics, but its own `Autoscale` export to that destination is unverified. Check [Storage or Event Hubs](https://learn.microsoft.com/azure/virtual-desktop/autoscale-diagnostics) with the plan owner for plan-level export. |
| FSLogix | `avd-files-diag` on `fileServices/default`. Verify file operations and the expected share. App Attach (not included in this release) owns separate file service diagnostics. |
| Core Key Vault | `avd-keyvault-audit` sends `AuditEvent` to `AZKVAuditLogs` in dedicated mode. Check native metrics for availability and latency. External vaults remain with their owners. |
| Workload VNet and NSGs | Resource events only. Check separately managed flow logs for traffic and test private DNS and reachability from the client subnet. |
| Recovery Services vault | Check the configured vault diagnostics and verify actual backup jobs and recovery points separately. |

The kit deploys no monitoring dashboards, alerts, health models or automated remediation.

## Guest telemetry

The [Windows DCR](../infra/modules/monitoring-agent.bicep) sends two streams to the selected workspace.

| Table | Collection |
| --- | --- |
| `Perf` every 30 seconds | Disk queues and latency, memory, CPU, per-process and per-session input delay, RemoteFX TCP RTT and UDP bandwidth |
| `Perf` every 60 seconds | C: free space and transfer latency, active, inactive and total Terminal Services sessions |
| `Event` | All System events, Application errors and warnings, levels 0/2/3/4 from two Terminal Services and two FSLogix channels |

Check [counter and channel coverage](https://learn.microsoft.com/azure/virtual-desktop/insights-costs)
on each image under representative load. Session counters require sessions. AMA
`Heartbeat` alone cannot establish counter collection, broker health or profile attachment.

## Azure runtime acceptance

1. Reconcile [all batches and registrations](avd-operational-queries.md#inventory-and-power-state),
   including partial deployments. Identify running hosts past startup grace. Check each
   VM's AMA status, identity, association target and the Insights Check Configuration workbook.
2. Run the [telemetry gap query](avd-operational-queries.md#missing-guest-and-platform-telemetry).
   Verify fresh AMA `Heartbeat`, actual `Perf` samples and emitted `Event` channels by VM ID.
   Compare broker heartbeat separately. Check ingestion delay, destination, table access,
   quota and network paths before diagnosing an outage.
3. Exercise an approved feed refresh, sign-in, disconnect, reconnect and sign-out.
   Correlate AVD events with [profile attachment](fslogix.md#operational-validation)
   and Files transactions. Check a known vault operation and relevant network and backup
   activity. Record resource IDs, UTC times, destination and observed latency.
4. For active plans, confirm successful evaluations before checking [Autoscale failures](avd-operational-queries.md#pooled-autoscale-failures).
   Compare [agent and drain history](avd-operational-queries.md#agent-updates-and-persistent-drain)
   with current state and maintenance records. Mark unexercised signals as unverified.

## Avoid gaps and duplicate ingestion

Before changing owners, inventory policy remediation, diagnostic categories, Insights
rules, agents and all VM associations. Resolve overlapping exports and DCRs with the
owner. Review [stack unmanage and denies](core-redeployment.md#ownership-and-stack-safety)
before omitting a setting. Verify the replacement route receives data.

Measure billable ingestion by table and destination during a busy period. Include VM
uptime, session and process counts, Files activity and retention. A [daily cap](https://learn.microsoft.com/azure/azure-monitor/logs/daily-cap)
can interrupt ingestion. Check for duplicate samples and exports before increasing it.
