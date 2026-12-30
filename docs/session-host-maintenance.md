# Session host maintenance

Core configures the host pool's agent policy and the pooled scaling plan. Compute
owns the VMs. Operators coordinate availability, exceptions and recovery across batches.

| Task | Control |
| --- | --- |
| Update the AVD agent, side-by-side stack and Geneva Monitoring agent | [Scheduled Agent Updates](https://learn.microsoft.com/azure/virtual-desktop/scheduled-agent-updates) on running hosts |
| Service Windows and applications | Use your own patching process and arrange any reboots |
| Replace the image | [Deploy a replacement Compute batch](image-lifecycle.md#deploy-a-replacement-compute-batch) |

## Check the effective schedule

Check the deployed pool policy and **Enable autoscale** on the assignment. New pooled
profiles start with the association disabled. [Activate after acceptance](core-redeployment.md#accept-hosts-and-activate-autoscale).
Agent updates run independently of Autoscale. An update window cannot start a VM.

| Core profile | Pooled capacity schedule | Agent window |
| --- | --- | --- |
| Productivity and Engineering in [Development](../infra/env/dev-base.bicepparam) and [Production](../infra/env/prod-base.bicepparam) | Weekdays, Saturday-only Weekend and Sunday Maintenance | Sunday 12:00–14:00, `W. Europe Standard Time` |
| [ALZ](../infra/env/alz-base.bicepparam), [brownfield](../infra/env/brownfield.bicepparam), [dev](../infra/env/dev.bicepparam) | Weekdays only, no dedicated Sunday ramp-up | Omitted or null, verify the AVM default on the pool |
| [Personal](../infra/README.md#host-pool-and-scaling) | `deployScalingPlan` must be `false`; Core ignores inherited Pooled schedules | Check the pool policy and arrange host uptime individually |

For the Sunday Maintenance schedule, both settings use the same Windows time zone.

| Local time | Action |
| --- | --- |
| 11:00 | Ramp up to a 100% minimum. Check starts and allow an hour for readiness. |
| 12:00 | Peak begins. Keep hosts running through the two-hour update window. |
| 15:00 | Ramp down after an hour's margin. Minimum is 0% in Development and 10% in Production. |
| 16:00 | Off-peak begins. `ZeroSessions` and no forced logoff allow occupied hosts to remain on. |

Budget for the full pool during maintenance. **100% is a target.** Failed starts,
exclusions and unhealthy agents can leave individual hosts unserviced.

## Change the window

- In `managementPlane.agentUpdate`, set `type: 'Scheduled'` and one or two
  `maintenanceWindows` with a day and start hour (0–23). Each lasts two hours.
  Use `useSessionHostLocalTime: false` and set `maintenanceWindowTimeZone` to
  `scalingPlanTimeZone`. Local mode follows each VM's zone, which may be UTC.
- Omission and explicit null reach the [host pool module](../infra/modules/management-plane.bicep)
  as null. The pinned AVM declares Sunday noon in host local time. Verify the effective
  setting after deployment. Explicit `type: 'Default'` allows updates at any time.
- Keep one scaling plan. A custom `scalingPlanSchedules` list replaces the
  [built-in schedules](../infra/modules/scaling-plan.bicep). Include each day at most
  once. Copy the full Sunday schedule and agent policy from the Development base
  to opt in. Preserve startup and completion margins.
- Unscheduled days inherit the preceding off-peak configuration until the next ramp-up.
  Weekday-only plans carry Friday through Sunday. Removing Maintenance leaves Saturday's
  off-peak settings in effect unless you add Sunday to Weekend. The built-in weekend
  schedule covers both days with zero minimums.
- Apply changes through a [full Core update](core-redeployment.md#independent-core-maintenance).
  Check the resulting plan, pool policy and next window.

## Pools without a maintenance schedule

For inactive plans, weekday-only schedules, Personal pools and excluded hosts, arrange
manual starts for every scheduled update window. Neither off-peak capacity nor Start VM
on Connect ensures each VM runs. Follow the [AVD connectivity recommendation](https://learn.microsoft.com/azure/virtual-desktop/faq)
of at least 20 minutes online per registered host every 90 days for certificate renewal.
Check missed windows promptly. After four attempts the broker can force an update,
and critical updates can occur outside the window.

## Maintenance exceptions

1. Record the affected hosts, original power and admission states, owner and expiry.
   Check [effective permissions](core-redeployment.md#ownership-and-stack-safety).
   For Compute redeployment, [pause Autoscale](core-redeployment.md#capacity-expansion-and-parallel-batches) first.
2. For host-specific work under active Autoscale, configure `managementPlane.scalingPlanExclusionTag`
   on the plan and apply that key to the VM manually. The key alone counts, even with
   an empty value. Excluded hosts receive no Autoscale power actions.
   The kit never tags hosts for exclusion. Check remaining capacity
   and arrange power for excluded hosts.
3. Enable drain and verify `AllowNewSession` is false. Exclusion alone permits new
   sessions and [Autoscale can override drain](https://learn.microsoft.com/azure/virtual-desktop/autoscale-scenarios)
   on included hosts. Wait for sign-out before disruptive work.
4. After the checks below, restore approved admission and power settings. Remove only
   temporary exclusion keys. Verify actual drain, tags and scaling behavior. If the plan
   was paused, [resume after acceptance](core-redeployment.md#accept-hosts-and-activate-autoscale).
   Keep unresolved hosts isolated and assign follow-up.

## Verify host health

After the first window and changes to schedules, exclusions or capacity, reconcile
[every batch and registration](avd-operational-queries.md#inventory-and-power-state).
Include failed deployments and unregistered VMs. In an authenticated PowerShell session
with `Az.DesktopVirtualization` and session-host read access, sample the pool repeatedly.

```powershell
Get-AzWvdSessionHost -ResourceGroupName '<metadata-group>' -HostPoolName '<pool>' |
  Select-Object Name, Status, LastHeartBeat, AgentVersion, UpdateState, AllowNewSession
```

- Check VM running state, successful provisioning, broker status (`Available`) and
  health checks. Observe advancing heartbeats for at least 20 minutes per host.
  This confirms a renewal opportunity. Heartbeat alone cannot prove renewal.
- Compare installed versions and update state with [agent diagnostics](avd-operational-queries.md#agent-updates-and-persistent-drain).
  An unchanged version can mean no update was available. Investigate failed updates,
  missed windows and stale heartbeats individually.

## Recovery of expired registration

For event 3277, `EXPIRED_MACHINE_TOKEN`, `INVALID_REGISTRATION_TOKEN` or
`IsRegistered` equal to 0, confirm the cause using [agent troubleshooting](https://learn.microsoft.com/troubleshoot/azure/virtual-desktop/troubleshoot-agent).
For authorized re-registration, reuse a valid [pool key](../compute/README.md#registration-key)
or coordinate issuance if needed. Keep it out of logs, command history and transcripts.

On the affected host, set `IsRegistered` to 0 and supply the key in `RegistrationToken`
under `HKLM:\SOFTWARE\Microsoft\RDInfraAgent`. Restart `RDAgentBootLoader`. Verify
`IsRegistered` returns to 1 and repeat the health checks before restoring access.
If recovery fails, keep the host drained and follow [batch recovery](core-redeployment.md#failed-incoming-batch-and-retry).
