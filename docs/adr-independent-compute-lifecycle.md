# ADR: Independent Compute Lifecycle

**Status:** accepted architecture; Azure runtime qualification outstanding.

## Decision

Adopt Option C: one shared Core subscription Deployment Stack per workload and one
subscription Compute Deployment Stack per independently managed/retired session-host
batch. Multiple batches may share a Standard host pool, Compute group and approved
image version. No second VM provisioning path or compatibility layer remains.

Core owns the functional groups, management plane, scaling/agent maintenance,
network/Private Link, storage, CMK/DES/identities, shared RBAC, LAW/DCR and backup
vault/policies. Its Compute group is unconditional, deliberately overriding the
no-empty-group convention. Compute references these dependencies and owns only its
VM population, declared VM-specific resources and configured Personal protected items.
Provider-created resources are not automatically stack-owned.

Registration keys are issued/retrieved by an authorized operator and passed securely
to Compute. Core pins host-pool AVM 0.8.2 with `tokenValidityLength: ''`:
the published ARM emits `registrationInfo: null`. This is not a verified guarantee of
token preservation on Azure updates; the AVM's own secure token output also needs runtime
qualification. No token broker or AVM upgrade is introduced.

Pooled autoscale association defaults disabled, with the same plan/RBAC retained.
After Compute and workload acceptance an authorized Core update enables it. Existing
entitled Standard pools can admit newly registered hosts immediately; strict isolation
requires a separate pilot-only Standard pool. Registration is not atomic drain admission.

## Consequences

Core maintenance no longer submits VM/extension/DCRA writes. A batch scales by changing
its `count`; separate batches, including different image versions, can coexist and retire
through their correct stack owner. Stable stack
names, nonoverlapping Windows names, explicit dependency consistency and multi-stack
inventory are operator responsibilities. Core and Compute use `DenyDelete` to support
authorized operational writes and actions. Operators must now review drift and limit
write permissions. `DeleteResources` on unmanage remains unchanged. See the
[stack transition guidance](core-redeployment.md#ownership-and-stack-safety).

This is a breaking greenfield cutover. Never apply shared-only Core over a VM-owning
stack without a separately approved ownership transition. Prefer parallel new test
resources. Personal retirement remains separately authorized until retained recovery
points and ownership are qualified.

See [ownership](architecture.md), [Compute configuration and secure handoff](../compute/README.md)
and the authoritative [manual lifecycle and runtime acceptance](core-redeployment.md).
