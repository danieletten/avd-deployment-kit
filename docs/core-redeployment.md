# Maintain Core and Compute deployments

For a first deployment, use the [Quickstart](quickstart.md) or the
[Core](../infra/README.md#quick-deploy) and [Compute](../compute/README.md#configuration)
guides. For changes, identify the owner before previewing or writing anything.

## Ownership and stack safety

| Owner | Scope | Deny mode |
| --- | --- | --- |
| Core | Shared resources, including the Compute group, DES, identities, login and power grants | `DenyDelete` |
| Each Compute batch | Its VMs, declared NICs, extensions, DCR associations and configured Personal protected items | `DenyDelete` |
| App Attach (not included in this release) | Separate stack and destinations | `DenyWriteAndDelete` |

**All three use `DeleteResources`.** Removing a managed resource from the template
can delete it even with deny protection. Resource groups detach. Inspect provider
dependencies separately, including disks, backup containers and broker registrations.
Multiple batches can share Core's Compute group and Standard pool without owning either.

### Check existing Core ownership

Inspect the exact stack in the target subscription. Repeat for each affected batch.

```powershell
az stack sub show --subscription '<subscription-id>' `
  --name avd-pdt-dev-swe --output json
```

1. Require a successful read, successful provisioning and no failed resources before
   routine updates. For a new name, confirm absence with a successful `az stack sub list`.
   Stop if the inventory cannot be read.
2. Compare managed IDs, actual resources and accepted parameters with the **full**
   proposed inventory. Reconcile drift and every removal. Stop on unknown ownership,
   Core-managed VMs or Core-owned App Attach resources or protection.
   **ARM deployment what-if omits stack-unmanage deletions.**
3. Reuse the stack name and location. Confirm the deny mode above and unmanage actions
   (resources delete, groups detach). Preserve approved excluded principals, actions
   and child scopes exactly. For Core, reproduce `--deny-settings-excluded-principals`,
   `--deny-settings-excluded-actions` and `--deny-settings-apply-to-child-scopes` as applicable.
4. Check effective RBAC and denies for the deployer, AVD and backup services across
   stacks, managed parents and platform scopes. A [stack deny on a group](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deployment-stacks#deny-settings-on-managed-resource-groups)
   does not cover unmanaged resources inside it, even with child scopes enabled.
   Exclusions grant no permissions. Restrict direct writes and Run Command under `DenyDelete`.

Stop on mismatched settings or blocked access. Obtain separate approval for a transition,
including full template replay. Never weaken protection or broaden exclusions to retry.
After a deny change, verify effective deny assignments and required write access on
**each customer-managed key**. Reconcile failed operations and inventory before retrying.

### Legacy VM-owning Core stacks

**Never apply shared-only Core to a VM-owning stack.** Omitted VMs, NICs, extensions,
associations and backup items can be deleted. Reusing names in Compute cannot transfer
ownership. Prefer parallel stacks with distinct resource names. Any transition needs a
separately approved inventory, deny review and plan to preserve data and recovery points.

## Independent Core maintenance

1. Assess session impact from network, storage, key, RBAC, scaling and agent policy
   changes. Leave stopped VMs off for Core-only work. Core submits no VM or extension updates.
2. Serialize host pool updates with [key issuance and registration](../compute/README.md#registration-key)
   across all batches. Core sets `tokenValidityLength: ''`. The [host pool module](../infra/modules/management-plane.bicep)
   uses an AVM that emits `registrationInfo: null`. Core exposes no token. Active key
   preservation and the AVM's secure output still need Azure qualification.
3. Follow [Quick deploy](../infra/README.md#quick-deploy) with the complete accepted private
   configuration, including the intended Autoscale state. Never submit a partial template
   to change one setting. Stop on unexpected preview changes, key changes or output failures.
4. Compare stack operations and resulting inventory with the approved changes. Verify
   permissions, shared dependencies and the actual pool association before releasing the pool.

## Capacity expansion and parallel batches

**Pause active Autoscale before controlled Compute work.** Have an authorized operator
clear **Enable autoscale** under **Scaling plan → Host pool assignments**. Keep the
association, schedules and grants; see [Core scaling configuration](../infra/README.md#host-pool-and-scaling).
Disabling deployment can remove managed resources. Empty schedules are rejected when
deployment is enabled.
Record `managementPlane.scalingPlanEnabled: false`
in the private Core configuration for subsequent writes. Verify the saved association
and wait for in-flight power actions to finish in Activity Log and VM instance view.
Plan capacity and costs during the pause. Start VM on Connect remains independent.

### Control admission

For new pools, restrict desktop, VM login and share grants to pilots before provisioning.
Use the pilot group for `AVD_USERS_GROUP_OBJECT_ID` where required. Keep Autoscale disabled.
In an entitled Standard pool, sessions can arrive between registration and drain.
An exclusion tag cannot block users. For strict isolation, use a **separate
pilot-only Standard pool**.

Before any Compute deployment, compare the private file with
[current Core outputs](../compute/README.md#corecompute-consistency). Use the
[secure Compute handoff](../compute/README.md#secure-native-deployment-handoff).

### Expand an existing batch

Reserve the extended range across all batches and check quota. Follow [scale out](../compute/README.md#scale-out)
on the same stack, increasing only `sessionHosts.count`. Existing hosts need running,
ready guest agents for extension work. **Reducing the count is retirement.**

### Deploy a parallel batch

Use a [separate stack and file](../compute/README.md#advanced-parallel-batch) for independent
retirement, rollback or a [different approved image](image-lifecycle.md#deploy-a-replacement-compute-batch).
Record pool ID, stack, prefix, start index, count and exact image. Reserve nonoverlapping
prefix/index ranges, including future growth. Different stack names alone cannot prevent collisions.
Keep the accepted batch intact.

### Accept hosts and activate Autoscale

1. Reconcile every batch and check [registration and agent versions](../compute/README.md#registration-and-acceptance),
   pilot sign-in, [profile isolation and persistence](fslogix.md#operational-validation),
   applications, security, [telemetry](monitoring-foundation.md#azure-runtime-acceptance)
   and configured backup. Keep failed hosts out of service.
2. For approved activation or resumption, review the current schedule for immediate power
   actions. Persist `managementPlane.scalingPlanEnabled: true` in the authoritative private
   Core file and apply the [full Core update](#independent-core-maintenance). Verify the
   actual association and retain that value for later updates. Shipped examples reset it to false.
3. Release production access only after approval. Record accepted inventory and capacity.

## Failed incoming batch and retry

1. Preserve accepted capacity, restrict admission and keep Autoscale paused. Compare
   expected names with stack resources, failed deployment operations, actual VMs, NICs,
   disks, extensions and [registrations](avd-operational-queries.md#inventory-and-power-state).
   Missing outputs can hide partial or unregistered hosts.
2. Fix the network, access, image, guest or extension failure. Coordinate replacement
   of expired keys with all pool operators. Obtain approval to start affected hosts
   for extension work and verify guest agent readiness.
3. Retry the same stack, file, image and range with valid secure inputs. Recheck actual
   state and [accept the hosts](#accept-hosts-and-activate-autoscale). Never resume
   Autoscale automatically on failure.

## Rollback and explicit retirement

For Pooled rollback, drain the failed batch and verify the last accepted batch and
artifact can serve users before restoring access or Autoscale. Follow
[image rollback](image-lifecycle.md#rollback-and-retirement) if replacement is required.

**Retirement requires separate approval. Lowering `count` deletes the highest-numbered
omitted hosts.** Use these steps only for stateless Pooled hosts.

1. Verify the owner stack, sessions, disks, directory/device records, registrations
   and recovery assets. [Pause Autoscale](#capacity-expansion-and-parallel-batches).
2. Apply [drain and exclusion controls](session-host-maintenance.md#maintenance-exceptions).
   Wait for sign-out, including disconnected sessions. Never force logoff without approval.
3. Redeploy the owning Compute stack with the approved lower count, or delete the entire
   batch through its stack with `DeleteResources`. Never delete Core or the shared group.
4. Reconcile partial deletions, provider leftovers and stale registrations with their
   owners. Verify other batches and shared resources before [resuming](#accept-hosts-and-activate-autoscale).
   Block Core teardown while any Compute, App Attach or recovery dependency remains.

## Personal desktops

**Do not use Pooled retirement.** Obtain a separate plan approved by the assignment and
vault owners. Record Automatic or Direct assignments and recovery ownership. Copy Core's
protection intent into Compute. When protection is required, supply the Enhanced/V2
policy ID. Verify enrollment, first recovery point and restore for protected VMs.
Core owns the vault and policy. Compute owns the declared protected item.

Distinguish VM deletion, protected-item or backup-data deletion, [stop protection and retain
data](https://learn.microsoft.com/azure/backup/backup-azure-manage-vms) and recovery-point expiry.
Stack removal can delete a protected item. Neither VM deletion nor soft delete guarantees
retention. Qualify effective denies, continued access and retention before retirement.
Arrange assignment changes separately.

## Runtime qualification required

In an authorized non-production environment, record IDs, operator, UTC times and results
without secrets. Exercise supported joins, CMK and monitoring choices, external
dependencies, invalid scope rejection, Files isolation and applicable App Attach integration.

| Exercise | Verify |
| --- | --- |
| Shared pool and group | Same and different images, disjoint batch resources, correct pool tags and coordinated registrations |
| Core replay | No VM, NIC, extension or VM association writes, including on deallocated hosts. Verify key and secure output behavior with and without an active key and after expiry. |
| Access and maintenance | Check delete protection and permitted power, registration and backup actions. Test pilot isolation, pause, drain, resume and [scheduled updates](session-host-maintenance.md). |
| Failed batch and Pooled retirement | Partial inventory found, retry safe, accepted capacity preserved and only the approved batch removed |
| Personal recovery | Required policy enforced, assignments verified and retained recovery points restorable under the agreed owner |
