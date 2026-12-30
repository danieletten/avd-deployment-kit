# Azure Virtual Desktop Deployment Kit

## Work from the implementation

- Inspect the active Bicep, tracked examples, scripts, workflow and relevant decisions
  before editing. Identify the operator problem and make the smallest coherent change.
- Prefer native Azure capabilities, typed Bicep and pinned, published AVM resource modules.
  Verify contracts against the exact versions. Change module versions, APIs or CI/CD only on request.
- Keep orchestration in Bicep. Avoid generic frameworks, naming engines, compatibility
  layers, deployment wrappers, scripted preflights and unnecessary automation.
  Keep [operator utilities](../tools/README.md) optional and independent of deployment.
- Report breaking changes, including effects on names, IDs, deterministic role assignments,
  replacement and stored data. Protect existing test resources throughout this pre-release phase.
- Treat local `/archive` as optional read-only history. Never modify, delete, commit or
  publish it. Do not depend on private knowledge repositories.

## Keep configuration explicit

- Put environment values in the owning component's `env/*.bicepparam`. Show effective
  defaults in supported examples, preserve dynamic defaults and comment out opt-ins
  activated by presence. Update examples and documentation with the contract.
- Import shared types from [infra/types.bicep](../infra/types.bicep) and reuse
  [common tags](../infra/modules/tags.bicep). Keep component types local and dependencies
  one-way into shared code. Prefer existing resources, full IDs and actual outputs.
- Follow [Core naming](../infra/README.md#resource-groups-and-names) and
  [inheritance](../infra/README.md#parameter-inheritance-and-local-overrides).
  Keep flat group inputs, major names in typed components and stable explicit naming seeds.
  Preserve technical identifiers unless explicitly changed. Use Productivity and Engineering
  in prose, `productivity` and `engineering` in full identifiers, and `pdt` and `eng` where
  compact names are needed.
- Use generic placeholders. Never move, edit, stage or delete private local parameters or
  backups automatically. Keep customer identifiers, reports and raw logs out of Git.
- Use `@secure()` and the [Compute handoff](../compute/README.md#secure-native-deployment-handoff).
  Keep credentials and registration tokens out of parameter files, operator-set environment variables,
  literal arguments, logs and outputs. Disable debug and transcripts. Remember that
  `readEnvironmentVariable()` runs at compilation. Never publish compiled parameter JSON.

## Preserve ownership and security

- Respect [resource placement](../docs/architecture.md#components-and-ownership) and
  [independent lifecycles](../docs/adr-independent-compute-lifecycle.md). Keep destinations
  workload-owned. Never adopt or retag referenced resources. Check immutable group locations.
  Keep `standalone` and `alzIntegrated` distinct. Preserve DNS ownership guards, Private Link,
  encryption, least-privilege RBAC, diagnostics and backup. Fail closed on missing dependencies.
- [Core](../infra/README.md) owns shared infrastructure and the Compute group even when empty.
  Never orchestrate independent components, issue registration keys or deploy VMs from Core.
  Keep the empty token lifetime and coordinate pool updates with registration.
- Core selects [private DNS ownership](../infra/README.md#private-dns-ownership)
  independently of deployment mode and VNet ownership. Connection and feed share the
  WVD zone. Shared AVD global discovery is platform-owned and never deployed by Core.
- [Compute](../compute/README.md) owns one Standard pool batch per subscription stack.
  Keep environment files directly deployable and one VM provisioning path. Preserve
  explicit dependency choices, pool/group identity and environment checks, the exact
  reserved `avdHostPoolResourceId` tag and nonoverlapping host names. Retain protected,
  endpoint-first registration after VM join, bootstrap and monitoring work.
- Preserve [stack safeguards](../docs/core-redeployment.md#ownership-and-stack-safety).
  Core and Compute use `DenyDelete`. App Attach uses `DenyWriteAndDelete`. All use
  `DeleteResources`. Preserve exclusions and child scopes. Stop on mismatches or legacy
  VM ownership. Never infer unmanage safety from ARM what-if or weaken denies to retry.
- Treat count reductions as retirement and image changes as parallel batches. Preserve
  pilot admission, explicit [Personal recovery approval](../docs/core-redeployment.md#personal-desktops)
  and shared resources needed by other owners or retained recovery points.
- Keep the native Core CLI and single Compute stack command. No credential caches.
  Verify Compute inputs against current Core outputs before deploying.
- Keep one pooled plan with [scoped power grants](../docs/architecture.md#power-management).
  Start disabled, retain the association when paused and persist approved activation through
  full Core updates. Never automatically resume after failure. Keep [agent maintenance](../docs/session-host-maintenance.md)
  independent of scaling. Never apply exclusion tags automatically.
- Preserve [FSLogix](../docs/fslogix.md) share-scoped access, default `None`, identity-specific
  Kerberos behavior and greenfield bootstrap. Keep environment paths out of images.
  Restrict App Attach account-key access to
  its dedicated account and package grants to each package. Never extend Core's vault to App Attach.
- Keep [monitoring](../docs/monitoring-foundation.md) ownership explicit across workspace,
  resource diagnostics, shared DCR and per-VM AMA associations. Check policy overlap.
- Deploy [Image Builder and galleries](../image-builder/README.md) independently in incremental
  mode. Keep builder permissions and distribution in non-production. Preserve fresh
  [staging](../image-builder/README.md#staging-resource-groups) per new template, a single
  generation seed and AVM naming. Never manage service-created staging groups or their RBAC.
  Use actual template outputs and preserve the non-production gallery stage guard.
- Preserve [image compatibility](../docs/image-lifecycle.md#image-compatibility), native
  validation and manual approval. Copy the approved version without rebuilding. Pin exact
  gallery versions in Compute. Retain `allowUpdateImage: false` on gallery definitions.
  No automatic promotion, conversion or pruning.

## Maintain the guides

- Write for experienced Azure and AVD engineers. Document current behavior and actions.
  Give each topic one authoritative home and link to it using repository-relative paths.
- Keep the [README](../README.md) short and navigable. Use component READMEs for
  configuration and deployment, architecture for enduring decisions and operational
  guides for tasks, failure modes and recovery. Keep destructive warnings beside the action.
- Remove stale instructions. Keep experiments, commit comparisons, implementation history
  and speculative roadmaps out of guides. Put change-specific evidence in the PR.

## Validate and report

- For Bicep or configuration changes, run [credential-free compilation](../CONTRIBUTING.md#local-compilation-checks)
  for all five entrypoints and tracked parameter files. Stop on errors. Update public
  descriptions and types and [regenerate affected references](../CONTRIBUTING.md#generated-references).
  Never edit generated references by hand.
- For documentation-only changes, check links, anchors, commands, example syntax and
  `git diff --check`. No compilation required. Review the diff for scope and private data.
- Keep [CI](workflows/validate.yml) focused on compilation. Do not add E2E, Pester,
  custom validators or workflows for ordinary fixes.
- Never authenticate to Azure or run live operations, including what-if, without explicit
  authorization. Confirm the non-production target before deployment or teardown.
- Report operator impact, documentation reviewed or regenerated, checks run, failures
  and gaps. Compilation cannot establish Azure deployment success, idempotency or recovery.
