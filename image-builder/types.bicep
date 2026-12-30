metadata name = 'AVD - Image Builder Types'
metadata description = 'Exported configuration types for the independent Image Builder and gallery deployments.'

@export()
@sealed()
@description('Marketplace base image overrides. Omitted publisher, offer and SKU inherit the selected preset; omitted version defaults to latest. Gallery resource IDs are not supported.')
type marketplaceImageReferenceConfig = {
  publisher: string?
  offer: string?
  sku: string?
  version: string?
}

@export()
@description('A native Azure Image Builder customizer (ARM-shaped PowerShell, File, WindowsRestart, WindowsUpdate, or another supported Windows type). Array order is execution order.')
type imageCustomizerStep = object

@export()
@description('Native Windows post-customization validation. Use File for reviewed validation artifacts and PowerShell for installed component/policy checks with terminating errors. A failing validator prevents distribution; AVD integration requires separate session-host acceptance.')
type imageValidationStep = {
  type: 'PowerShell' | 'File'
  name: string?
  inline: string[]?
  scriptUri: string?
  sourceUri: string?
  destination: string?
  sha256Checksum: string?
  validExitCodes: int[]?
  runElevated: bool?
  runAsSystem: bool?
}

@export()
@sealed()
@description('Optional provenance on produced gallery versions through native AIB artifactTags. Records configured source inputs, not resolved Marketplace versions, hashes, approval or certification. Omit to retain AVM source-tag defaults.')
type imageProvenanceConfig = {
  @minLength(1)
  @maxLength(256)
  @description('Workload label for the image artifact, independent of the builder resource workload tag. Environment is taken from the existing builder environment parameter.')
  workload: string

  @minLength(1)
  @maxLength(256)
  @description('Optional, non-secret source commit or release revision explicitly supplied by the consumer. Not discovered or verified by Bicep; unchanged native runs retain this value.')
  sourceRevision: string?
}

@export()
@description('A workplace profile definition. Use identical metadata in the non-production and production galleries.')
type imageDefinitionConfig = {
  @minLength(1)
  name: string
  @minLength(1)
  publisher: string
  @minLength(1)
  offer: string
  @minLength(1)
  sku: string

  @description('Required. OS disk controller capability. Use "SCSI, NVMe" only after verifying source drivers and capability metadata; "SCSI" for SCSI-only sources. Existing Azure definition feature updates are not enabled here.')
  diskControllerType: 'SCSI' | 'SCSI, NVMe'
}

@export()
@description('Existing build-network references only. The network owner must preassign required read/join permissions to the template identity before a build.')
type imageBuildNetworkConfig = {
  @minLength(1)
  subnetResourceId: string
  containerInstanceSubnetResourceId: string?
  proxyVmSize: string?
}

@export()
@description('''AVD base image preset (selects the marketplace publisher/offer/SKU together with windowsVersion):
- MultiSession: Windows 11 Enterprise multi-session (windows-11 / win11-<ver>-avd) - the standard pooled AVD image.
- MultiSessionM365: Windows 11 Enterprise multi-session + Microsoft 365 Apps (office-365 / win11-<ver>-avd-m365).
- Personal: Windows 11 Enterprise single-session (windows-11 / win11-<ver>-ent) - for Personal host pools.''')
type imagePresetType = 'MultiSession' | 'MultiSessionM365' | 'Personal'

@export()
@description('Accepted WindowsOptimization.ps1 categories in the 2024-03-27 Microsoft script. All includes Edge, RemoveLegacyIE and RemoveOneDrive; select individual categories to omit those operations.')
type windowsOptimizationCategory = 'All' | 'WindowsMediaPlayer' | 'ScheduledTasks' | 'DefaultUserSettings' | 'Autologgers' | 'Services' | 'NetworkOptimizations' | 'LGPO' | 'DiskCleanup' | 'Edge' | 'RemoveLegacyIE' | 'RemoveOneDrive'

@export()
@description('Presence opts into MultiMediaRedirection.ps1. Even with both browsers false, the script installs VC++ and the MMR host; false does not remove existing browser policies or software.')
type multimediaRedirectionConfig = {
  @description('Force-install the MMR extension policy for Edge.')
  enableEdge: bool

  @description('Force-install the MMR extension policy for Chrome. The script also installs Chrome if it is not detected.')
  enableChrome: bool

  @minLength(1)
  @description('VC++ x64 redistributable download URL passed to VCRedistributableLink. Use a trusted, non-secret URL.')
  vcRedistributableLink: string
}

@export()
@description('Convenience-mode Microsoft customizations (Azure/RDS-Templates), in predefined order. Cannot be combined with the complete native customizeSteps sequence.')
type avdBuiltInScriptsConfig = {
  @description('Install these Windows language packs (e.g. ["English (United States)", "Dutch (Netherlands)"]). The first entry is also set as the default UI language.')
  languagePacks: string[]?

  @description('Configure time zone redirection (the session inherits the client time zone). Defaults to false.')
  timezoneRedirection: bool?

  @description('Omit to skip MMR. Supply all supported script arguments explicitly; no browser is selected by default.')
  multimediaRedirection: multimediaRedirectionConfig?

  @description('Run the Microsoft VDOT-based script with these exact categories; omit or use [] to skip. All retains upstream behavior, including RemoveLegacyIE and RemoveOneDrive. There is no exclusion list.')
  windowsOptimizations: windowsOptimizationCategory[]?
}

@export()
@description('One non-production workplace image build profile. Gallery definitions are owned by a separate deployment. Builds and SourceImage triggers are opt-in.')
type imageBuildConfig = {
  @minLength(1)
  @description('Required. Explicit image-builder identity name.')
  identityName: string

  @minLength(1)
  @description('Required. Image template prefix. Automatic named staging adds an eight-character generation suffix before the pinned AVM timestamp. The complete name must fit 64 characters: at most 35 prefix characters in automatic mode, otherwise 44. Use actual name/ID outputs.')
  templateName: string

  @minLength(1)
  @description('Optional. Full ID of a pre-existing, empty staging group in the template subscription and region, dedicated to this actual template. Grants its identity Contributor only on that group. Mutually exclusive with stagingResourceGroupNamePrefix. Each new template requires a fresh pre-created group. Omit both staging properties for native IT_* staging. See docs/image-lifecycle.md.')
  stagingResourceGroupResourceId: string?

  @minLength(1)
  @maxLength(81)
  @description('Optional. AIB-created staging group prefix using ASCII letters, digits, underscores, periods, parentheses or hyphens. An eight-character generation suffix is appended; the complete group name is at most 90 characters. Mutually exclusive with stagingResourceGroupResourceId. Omit both staging properties for native IT_* staging.')
  stagingResourceGroupNamePrefix: string?

  @minLength(1)
  @description('Distribution custom role display name. Defaults to a name containing the dedicated identity name.')
  distributionRoleName: string?

  @description('Supplies the default Marketplace publisher, offer and SKU. Defaults to MultiSession (Windows 11 Enterprise multi-session).')
  imagePreset: imagePresetType?

  @description('Windows release used in the preset-derived SKU. Defaults to "26h2".')
  windowsVersion: string?

  @description('Overrides individual Marketplace source fields. Omitted publisher, offer and SKU keep their preset-derived values. The source version defaults independently to "latest" and is distinct from the output gallery version. Setting only version keeps the preset selection.')
  baseImage: marketplaceImageReferenceConfig?

  @minLength(1)
  @description('Required. Existing definition name in the non-production gallery. Must match a definition in the separate gallery deployment.')
  imageDefinitionName: string

  @description('Optional convenience-mode Microsoft scripts. Cannot be combined with customizeSteps; use explicit native steps when controlling ordering.')
  avdBuiltInScripts: avdBuiltInScriptsConfig?

  @description('Select the Azure/RDS-Templates "CustomImageTemplateScripts" dated folder under master. Defaults to "2024-03-27"; this is not an immutable content pin. Category types reflect that script version.')
  builtInScriptsVersion: string?

  @description('Complete native customization sequence, passed unchanged and in order. No scripts, package managers, updates or restarts are inserted. Cannot combine with avdBuiltInScripts or installWindowsUpdates.')
  customizeSteps: imageCustomizerStep[]?

  @description('Convenience mode only: append Windows Update after Microsoft scripts. Defaults to true when customizeSteps is omitted.')
  installWindowsUpdates: bool?

  @description('Native validators in execution order. Any failure blocks distribution; no override to publish a failed image is exposed.')
  validationSteps: imageValidationStep[]?

  @description('Optional native gallery artifact provenance. Supply workload and optionally sourceRevision; definition, environment, configured Marketplace source and template prefix/group are derived. Replaces AVM default artifact tags, not resource tags. Actual timestamped template ID and resolved source version require run evidence.')
  provenance: imageProvenanceConfig?

  @description('Start an asynchronous build on template creation/update. Defaults to false so permissions, network prerequisites and scripts can be reviewed first.')
  autoBuild: bool?

  @description('Opt-in SourceImage trigger, non-production only. Defaults to false; requires source version latest and no fixed imageVersion. Invalid combinations fail rather than silently disabling the trigger.')
  rebuildOnNewSourceImage: bool?

  @description('Enable native VM boot optimization. Defaults to true.')
  optimizeVmBoot: bool?

  @description('Template deletion lock. Defaults to CanNotDelete. None requires a deliberate operational exception.')
  lockKind: ('CanNotDelete' | 'None')?

  @description('Existing dedicated build subnet and optional isolated-build ACI subnet. No network resources or platform role assignments are adopted.')
  buildNetwork: imageBuildNetworkConfig?

  @description('Size of the temporary build VM. Defaults to Standard_D4s_v5.')
  buildVmSize: string?

  @description('OS disk size (GB) of the build VM. Defaults to 128.')
  buildOsDiskSizeGb: int?

  @description('Image build timeout in minutes (0 = AIB default of 240). Defaults to 0.')
  @minValue(0)
  @maxValue(960)
  buildTimeoutInMinutes: int?

  @description('Version for the produced gallery image (Major.Minor.Build). When omitted AIB calculates one.')
  imageVersion: string?

  @description('Regions to replicate the produced image to. Defaults to the deployment region only.')
  replicationRegions: string[]?

  @description('Non-production image replica storage. Defaults to Standard_LRS for regional compatibility; choose Standard_ZRS where supported. Production promotion has separate replica/storage settings.')
  storageAccountType: ('Standard_LRS' | 'Standard_ZRS')?

  @description('Exclude build candidates from implicit latest selection. Defaults to true. Consumers should use an explicit version ID.')
  excludeFromLatest: bool?
}
