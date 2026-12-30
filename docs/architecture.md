# Azure Virtual Desktop workload architecture

## Solution overview

One Core deployment provides a Standard AVD host pool, desktop application group,
workspace and shared services. Independent Compute batches register session hosts
in that pool. Operators can replace a batch while keeping the desktop endpoint,
profile storage and previous hosts available for rollback.

[![Pooled AVD workload with two Compute session hosts and Core services](images/avd-solution-architecture.png)](images/avd-solution-architecture.svg)

The diagram shows a pooled workload with managed storage, networking and monitoring.
The [Quickstart](quickstart.md) uses the same service boundaries with one host.
Image Builder and App Attach are optional deployments with separate lifecycles.
App Attach is under development and not included in this release. Its design is
described here for context.

### Connection and provisioning flow

1. Core publishes the desktop application group through the workspace and grants
   the configured principal access. The pool can exist without any VMs.
2. Compute uses the existing subnet, Compute resource group and selected image.
   It configures each VM, then registers it with an operator-supplied pool key.
   Core never invokes a Compute deployment.
3. The AVD service brokers an entitled user's connection to an available host.
   The examples allow public client connections and use a private host-pool
   connection endpoint for session hosts.
4. At sign-in, FSLogix accesses Azure Files under the user's identity. Optional
   App Attach packages use separate storage and assignments. A successful desktop
   connection establishes neither profile persistence nor application availability.

## Components and ownership

| Deployment | Owns | Consumes |
| --- | --- | --- |
| [Core](../infra/README.md) | Shared workload groups, AVD resources, selected network, storage, encryption, RBAC, monitoring and backup | Platform dependencies selected by configuration |
| [Compute](../compute/README.md) | One batch of VMs, NICs, extensions, VM-specific DCR associations and configured Personal backup items | Existing Standard pool, Compute group, subnet, image and applicable shared services |
| [Galleries](../image-builder/gallery.bicep) | Separate non-production and production galleries, definitions and configured locks | Explicit image definition and compatibility settings |
| [Image Builder](../image-builder/README.md) | Non-production build identities, templates, configured triggers, locks and distribution permissions | Existing non-production gallery and definitions, selected staging and build network |
| App Attach (under development) | Dedicated storage, diagnostics, endpoints, optional owned CMK resources, package registrations and grants | Existing pool, subnet, DNS, logging and manually prepared package images |

Core, each Compute batch and App Attach use separate subscription Deployment Stacks.
Galleries and builders use regular incremental subscription deployments.
The [independent Compute decision](adr-independent-compute-lifecycle.md) allows
multiple batches to share one pool and Compute group. No deployment automatically
discovers and updates its consumers.

### Functional resource groups

| Destination | Placement and lifecycle |
| --- | --- |
| AVD Control | Always in the workload region. Holds AVD private endpoints, workload Log Analytics workspace, DCR, Key Vault and Recovery Services vault when deployed. |
| AVD Metadata | Host pool, workspace, desktop application group, scaling plan and associated access grants. Shares Control only when the two regions match. |
| Compute | Core always owns the group, even when empty. Core places the disk encryption set (DES), workload disk identity and applicable login and power grants here. Batch stacks reference the group. |
| Storage | Created for managed FSLogix. Contains the account, share, file endpoint, applicable storage identity and share grant. |
| Network | Created for a workload VNet, subnets and NSGs or workload-owned private DNS zones and VNet links. |
| Image infrastructure | Dedicated builder group and one group per gallery. Build staging is separate. |
| App Attach | Dedicated workload group. Packages use a separate metadata group only when packages exist and the regions differ. |

Destination groups are workload-owned. Declaring an existing group can change its tags
and bring it under stack management. Its location is immutable. Reference platform
dependencies by full resource ID and keep them outside these destinations.
See [Core group and naming rules](../infra/README.md#resource-groups-and-names).

### Image and application boundaries

The builder identity receives a custom distribution role in the dedicated
non-production gallery group. Its permissions include managed image writes and
deletes, which makes the group boundary important. The builder has no production
distribution grant. Builds publish versions separately from gallery deployment.

Test the exact candidate on session hosts and manually copy the approved artifact
to production. Compute consumes an explicit gallery version or a Marketplace reference.
Image publication leaves existing VMs unchanged. See [acceptance and promotion](image-lifecycle.md#perform-avd-acceptance).

App Attach references a pool without taking ownership of it. Its storage is isolated
because the Entra-joined path gives two service principals access to account keys.
Keep application binaries out of the profile account.

## Deployment scenarios

The integration mode selects power management behavior and influences diagnostic
defaults. DNS ownership is independent. Network, logging, encryption and backup
choices still depend on the actual [profile](../infra/README.md#core-profiles).

| Scenario | Workload responsibilities | Platform responsibilities |
| --- | --- | --- |
| Standalone development | Core creates the VNet, DNS, monitoring and subscription power grant. | Delegate a dedicated subscription, provide egress and complete identity setup. |
| Standalone production profiles | Core creates the network, DNS, monitoring and FSLogix snapshot protection. | Own the shared subscription power grant and provide recovery beyond the source account. |
| ALZ-integrated development profiles | Core creates workload networking, DNS, diagnostics and the DCR. | Preassign subscription power access. |
| ALZ profiles with existing spokes | Core uses existing subnets and creates service endpoints. | Own endpoint DNS registration, resolver paths, monitoring and the power grant. Assess backup separately. |
| Standalone brownfield | Core uses existing subnets and logging, registers endpoints in supplied DNS zones, creates a DCR and manages the subscription power grant. | Provide the zones, VNet links, forwarding and delegated access. |

A platform resource ID creates a dependency. Its owner must preserve access and
coordinate changes or retirement with all consuming stacks. In particular, Core
maintenance can affect live sessions through shared services without writing to VMs.

## Networking and connectivity

### Private endpoints and DNS

Core can create a VNet with separate host and endpoint subnets or reference existing
subnets. The managed subnets have distinct NSGs with default rules. Routing, peering,
firewall policy, resolver infrastructure and client connectivity remain external.

| Service | Endpoint placement | Azure Public DNS considerations |
| --- | --- | --- |
| Host pool and workspace | AVD Control, even with separate metadata | Core uses `privatelink.wvd.microsoft.com` for the configured AVD zone groups. |
| Managed Azure Files | Storage | Resolve the normal file hostname through `privatelink.file.core.windows.net`. |
| Workload Key Vault | AVD Control | Resolve the vault through `privatelink.vaultcore.azure.net`. |
| App Attach Files and owned vault | App Attach workload group | The stack references existing DNS or delegates registration to platform policy. |

Each Core stack explicitly selects [private DNS ownership](../infra/README.md#private-dns-ownership)
for its Files, vault and AVD endpoints, independent of VNet ownership. Verify
resolution from each consumer after policy remediation and RBAC propagation.

The examples leave the workspace feed endpoint disabled. Fully private clients
need private routes to the connection, feed and initial discovery endpoints,
typically over VPN or ExpressRoute. Initial discovery is a shared platform service:
the platform owns and maintains one shared `global` private endpoint for the
deployment estate, its `privatelink-global.wvd.microsoft.com` DNS resolution and
client connectivity. [Microsoft recommends](https://learn.microsoft.com/azure/virtual-desktop/private-link-setup)
a dedicated placeholder workspace with no application groups for that endpoint.
Core creates neither that endpoint nor its workspace or zone. Validate discovery,
feed download and session connection before restricting public client access.

### Outbound connectivity

Provide explicit outbound connectivity before deploying hosts. The kit supplies
neither NAT nor a firewall. Do not rely on implicit default outbound access or
open inbound RDP for registration.

- Allow [required AVD endpoints](https://learn.microsoft.com/azure/virtual-desktop/required-fqdn-endpoint),
  the Microsoft portal artifact, broker and returned agent download location.
  Validate DNS, proxy and firewall behavior from the target subnet.
- Preserve Azure VM guest agent traffic, identity and Kerberos connectivity,
  Windows activation and updates, and applicable monitoring and management endpoints.
- Test SMB TCP 445 from hosts to each file endpoint. Provide a private administration
  path for ACLs, package upload and restore operations.

## Identity and security

### User access

Core uses the same configured principal for the desktop, applicable login and
managed profile grants. Use a dedicated group whose membership suits all three.

| Principal | Role | Assignment scope |
| --- | --- | --- |
| Desktop users | Desktop Virtualization User | Desktop application group |
| Direct Entra join users with VM login enabled | Virtual Machine User Login | Core Compute group, including other batches in that group |
| Managed profile users | Storage File Data SMB Share Contributor | Profiles share |
| App Attach users | Desktop Virtualization User | Each declared package, independently of desktop access |

The desktop RDP property selects Entra authentication for direct Entra join.
Configure [Windows Cloud Login and Conditional Access](https://learn.microsoft.com/azure/virtual-desktop/configure-single-sign-on)
in the tenant. Domain join, hybrid registration, storage authentication and file
ACLs have separate prerequisites. Follow the [FSLogix identity matrix](fslogix.md#identity-and-authentication)
and test isolation before expanding access.

Compute gives each host a system-assigned identity. Only direct Entra join with
`intuneEnrollment` enabled passes the Intune MDM ID. Enroll hybrid hosts externally.
Check [multi-session management support](https://learn.microsoft.com/intune/solutions/azure-virtual-desktop-multi-session)
and keep enrolled device state out of images. Assign ongoing device and policy
management separately from provisioning.

### Power management

| Feature | Grant to the tenant AVD service principal | Owner |
| --- | --- | --- |
| Traditional pooled Autoscale | Desktop Virtualization Power On Off Contributor at subscription scope | Core by default in standalone. External in ALZ or with `standaloneAutoscaleRbacOwnership: 'externallyManaged'`. |
| Start VM on Connect without a pooled plan | Desktop Virtualization Power On Contributor on the Compute group | Core |

The [Autoscale grant](https://learn.microsoft.com/azure/virtual-desktop/autoscale-create-assign-scaling-plan#assign-permissions-to-the-azure-virtual-desktop-service-principal)
must precede plan deployment even when the association starts disabled. A group-level
grant is insufficient. Assign one durable owner in a shared subscription. Removing
a stack-managed subscription grant can disrupt other pools.

Core owns the plan, association and agent update policy. Operators control activation,
maintenance, exclusions and drain. A capacity target cannot guarantee individual
host readiness. See [session-host maintenance](session-host-maintenance.md).

### Encryption and key ownership

With CMKs enabled, Core creates a DES in Compute. The default combines platform
and customer keys for OS disks. Managed Files uses a separate storage key by default.
Encryption at host is an independent Compute setting.

Core provisions an RBAC vault with soft delete and purge protection unless the
workload selects an external vault. Each purpose has a dedicated user-assigned
identity with **Key Vault Crypto Service Encryption User** on its own key.
Workload keys default to RSA 4096, two-year expiry, rotation 90 days before expiry
and notification 30 days before expiry. The DES follows new versions by default.
Managed storage enables automatic version rotation independently.

For external CMKs, the platform supplies keys, identities, key grants, network access,
retention and rotation. Core leaves external key permissions untouched. Verify trusted
service access and effective permissions before first use and after rotation.
Retain recoverable keys for the lifetime of encrypted data and recovery points.

### Monitoring ownership and prerequisites

Core can send resource diagnostics to a new or existing Log Analytics workspace,
including `AuditEvent` for its own vault. Guest collection is independent. Core
creates the DCR and Compute deploys Azure Monitor Agent and per-VM associations
when given its ID. App Attach configures its own file service diagnostics.

Grant source and destination permissions to the responsible deployment or policy
identity. Platform owners provide assignments and remediation for external collection.
Check effective denies before switching owners. Omitting managed diagnostics can
delete settings before replacement policy takes effect. Verify actual ingestion
using the [monitoring runbook](monitoring-foundation.md).

## Regions and resilience

`location` places hosts, workload storage, VNet and supporting services. The existing
VNet must match this region. A Core DCR and its destination workspace must also share
the workload region. `avdMetadataLocation` selects a supported geographical AVD
metadata region for the pool, application group, workspace and scaling plan.
Separate placement accommodates resource group location policy. It provides no
regional failover. Regional Host Pools are outside this design.

Compute assigns zones by host index modulo the configured zone list. An empty list
requests non-zonal placement. Two production hosts starting at index zero use only
zones 1 and 2 of the three configured choices. Check SKU availability, quota, subnet
capacity and remaining session capacity after a failure or during a parallel rollout.

### Backup and recovery

Core owns the optional Recovery Services vault and both backup policies. Choose
redundancy before protecting the first item. Cross-region VM restore requires
`GeoRedundant`. The Files and VM schedules have independent retention settings.

| Asset | Protection and recovery boundary |
| --- | --- |
| Pooled hosts | Rebuild from a known image and accepted configuration. No VM backup. |
| Personal hosts | Compute enrolls VMs using Core's Enhanced/V2 policy when configured. [Retirement](core-redeployment.md#personal-desktops) requires explicit recovery-point and assignment decisions. |
| Managed profiles | Core can protect the share with Azure Files snapshots. The `prod-*` profiles use Premium ZRS and daily snapshots at 23:30 W. Europe Standard Time, retained 30 days. |
| App Attach | No built-in backup. Preserve package images, metadata and recovery procedures externally. |

**Files snapshots stay in the source account.** Vault redundancy does not replicate
them offsite. ZRS cannot recover a deleted account or handle regional loss. Plan and
test separate recovery for those events. Verify [Azure Files backup prerequisites](https://learn.microsoft.com/azure/backup/backup-azure-files),
including account-key access, trusted services, discovery, locks, snapshot leases and
private restore connectivity. Keep public access disabled during troubleshooting.

Production retains deleted shares for 30 days and deleted backup data for 14 days.
Share soft delete does not version individual files. Workload Key Vault retention
defaults to seven days, rises to 90 in `prod-*` and is immutable after creation.

## Design considerations and current limitations

- **Stack updates can delete data.** Core and Compute use `DenyDelete`, App Attach
  uses `DenyWriteAndDelete`, and all three use `DeleteResources` on unmanage.
  Stack updates can delete omitted resources and detach groups. ARM what-if cannot
  preview these deletions. Inspect [inventory and deny settings](core-redeployment.md#ownership-and-stack-safety)
  and preserve approved exclusions and child scopes. Limit direct writes and Run Command.
- **Changing ownership requires a migration decision.** Never replay shared-only Core
  over VM-owning or App Attach-owning stacks. Moving metadata or renaming resources
  changes IDs and can replace grants. Prefer separate greenfield resources. Keep Core
  and shared groups intact while batches, applications or recovery assets depend on them.
- **Registration is independent of admission.** Core requests no new registration
  token. Serialize key operations and Core updates until token behavior is qualified.
  A host in an entitled pool may immediately admit users. Use a separate pilot pool
  for strict isolation. See [rollout and recovery](core-redeployment.md).
- **Registration uses the Windows DSC extension.** Review the
  [March 31, 2028 retirement](https://learn.microsoft.com/azure/virtual-machines/extensions/dsc-windows)
  when planning host replacement. Qualify the [runtime scenarios](core-redeployment.md#runtime-qualification-required)
  for each deployed identity and network combination.
