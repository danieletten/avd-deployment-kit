# AVD - Standalone Image Builder

Regular subscription deployment of non-production image profiles. References a separately owned non-production gallery; never owns galleries or image versions.

## Navigation

- [Resource Types](#resource-types)
- [Parameters](#parameters)
- [Outputs](#outputs)
- [Cross-referenced Modules](#cross-referenced-modules)

## Resource Types

| Resource Type | Existing |
| :-- | :-- |
| `Microsoft.Compute/galleries@2026-03-03` | Yes |
| `Microsoft.Resources/resourceGroups@2025-04-01` | No |

## Parameters

| Name | Type | Required | Description |
| :-- | :-- | :-- | :-- |
| `environment` | `string` | Yes | Required. Environment tag for the builder, not an AVD Core dependency. |
| `generationId` | `string` | No | Optional. Generation seed for new image templates. Automatically generated for each deployment; specify a fixed value when a reproducible what-if/deployment pair is required. |
| `identityProvider` | `string` | No | Optional. Identity-provider tag metadata only. |
| `imageBuilds` | `array` | Yes | Required. Workplace build profiles. Each has its own identity, template and existing gallery definition. |
| `location` | `string` | Yes | Required. Region of the builder group and image templates. |
| `nonProductionGalleryResourceId` | `string` | Yes | Required. Full ID of the separately deployed non-production gallery in this subscription. Must have imageStage=nonProduction. |
| `resourceGroupImages` | `string` | Yes | Required. Dedicated workload-owned builder group, distinct from both gallery groups, Core and platform destinations. |
| `tags` | `object` | No | Optional. Consumer tags. |

### `environment`

- Allowed values: `acc`, `dev`, `prod`, `test`

### `generationId`

- Default value: `newGuid()`

### `identityProvider`

- Default value: `'EntraID'`

- Allowed values: `ADDS`, `EntraDS`, `EntraID`, `EntraIDKerberos`

### `imageBuilds`

- Min length: 1

- Properties:
  - `autoBuild` (`bool`): Start an asynchronous build on template creation/update. Defaults to false so permissions, network prerequisites and scripts can be reviewed first.
  - `avdBuiltInScripts` (`object`): Optional convenience-mode Microsoft scripts. Cannot be combined with customizeSteps; use explicit native steps when controlling ordering.
    - `languagePacks` (`array`): Install these Windows language packs (e.g. ["English (United States)", "Dutch (Netherlands)"]). The first entry is also set as the default UI language.
    - `multimediaRedirection` (`object`): Omit to skip MMR. Supply all supported script arguments explicitly; no browser is selected by default.
      - `enableChrome` (`bool`), required: Force-install the MMR extension policy for Chrome. The script also installs Chrome if it is not detected.
      - `enableEdge` (`bool`), required: Force-install the MMR extension policy for Edge.
      - `vcRedistributableLink` (`string`), required: VC++ x64 redistributable download URL passed to VCRedistributableLink. Use a trusted, non-secret URL.
        - Min length: 1
    - `timezoneRedirection` (`bool`): Configure time zone redirection (the session inherits the client time zone). Defaults to false.
    - `windowsOptimizations` (`array`): Run the Microsoft VDOT-based script with these exact categories; omit or use [] to skip. All retains upstream behavior, including RemoveLegacyIE and RemoveOneDrive. There is no exclusion list.
      - Allowed values: `All`, `Autologgers`, `DefaultUserSettings`, `DiskCleanup`, `Edge`, `LGPO`, `NetworkOptimizations`, `RemoveLegacyIE`, `RemoveOneDrive`, `ScheduledTasks`, `Services`, `WindowsMediaPlayer`
  - `baseImage` (`object`): Overrides individual Marketplace source fields. Omitted publisher, offer and SKU keep their preset-derived values. The source version defaults independently to "latest" and is distinct from the output gallery version. Setting only version keeps the preset selection.
    - `offer` (`string`)
    - `publisher` (`string`)
    - `sku` (`string`)
    - `version` (`string`)
  - `buildNetwork` (`object`): Existing dedicated build subnet and optional isolated-build ACI subnet. No network resources or platform role assignments are adopted.
    - `containerInstanceSubnetResourceId` (`string`)
    - `proxyVmSize` (`string`)
    - `subnetResourceId` (`string`), required
      - Min length: 1
  - `buildOsDiskSizeGb` (`int`): OS disk size (GB) of the build VM. Defaults to 128.
  - `buildTimeoutInMinutes` (`int`): Image build timeout in minutes (0 = AIB default of 240). Defaults to 0.
    - Min value: 0
    - Max value: 960
  - `buildVmSize` (`string`): Size of the temporary build VM. Defaults to Standard_D4s_v5.
  - `builtInScriptsVersion` (`string`): Select the Azure/RDS-Templates "CustomImageTemplateScripts" dated folder under master. Defaults to "2024-03-27"; this is not an immutable content pin. Category types reflect that script version.
  - `customizeSteps` (`array`): Complete native customization sequence, passed unchanged and in order. No scripts, package managers, updates or restarts are inserted. Cannot combine with avdBuiltInScripts or installWindowsUpdates.
    - `>Any_other_property<` (`any`)
  - `distributionRoleName` (`string`): Distribution custom role display name. Defaults to a name containing the dedicated identity name.
    - Min length: 1
  - `excludeFromLatest` (`bool`): Exclude build candidates from implicit latest selection. Defaults to true. Consumers should use an explicit version ID.
  - `identityName` (`string`), required: Required. Explicit image-builder identity name.
    - Min length: 1
  - `imageDefinitionName` (`string`), required: Required. Existing definition name in the non-production gallery. Must match a definition in the separate gallery deployment.
    - Min length: 1
  - `imagePreset` (`string`): Supplies the default Marketplace publisher, offer and SKU. Defaults to MultiSession (Windows 11 Enterprise multi-session).
    - Allowed values: `MultiSession`, `MultiSessionM365`, `Personal`
  - `imageVersion` (`string`): Version for the produced gallery image (Major.Minor.Build). When omitted AIB calculates one.
  - `installWindowsUpdates` (`bool`): Convenience mode only: append Windows Update after Microsoft scripts. Defaults to true when customizeSteps is omitted.
  - `lockKind` (`string`): Template deletion lock. Defaults to CanNotDelete. None requires a deliberate operational exception.
    - Allowed values: `CanNotDelete`, `None`
  - `optimizeVmBoot` (`bool`): Enable native VM boot optimization. Defaults to true.
  - `provenance` (`object`): Optional native gallery artifact provenance. Supply workload and optionally sourceRevision; definition, environment, configured Marketplace source and template prefix/group are derived. Replaces AVM default artifact tags, not resource tags. Actual timestamped template ID and resolved source version require run evidence.
    - `sourceRevision` (`string`): Optional, non-secret source commit or release revision explicitly supplied by the consumer. Not discovered or verified by Bicep; unchanged native runs retain this value.
      - Min length: 1
      - Max length: 256
    - `workload` (`string`), required: Workload label for the image artifact, independent of the builder resource workload tag. Environment is taken from the existing builder environment parameter.
      - Min length: 1
      - Max length: 256
  - `rebuildOnNewSourceImage` (`bool`): Opt-in SourceImage trigger, non-production only. Defaults to false; requires source version latest and no fixed imageVersion. Invalid combinations fail rather than silently disabling the trigger.
  - `replicationRegions` (`array`): Regions to replicate the produced image to. Defaults to the deployment region only.
  - `stagingResourceGroupNamePrefix` (`string`): Optional. AIB-created staging group prefix using ASCII letters, digits, underscores, periods, parentheses or hyphens. An eight-character generation suffix is appended; the complete group name is at most 90 characters. Mutually exclusive with stagingResourceGroupResourceId. Omit both staging properties for native IT_* staging.
    - Min length: 1
    - Max length: 81
  - `stagingResourceGroupResourceId` (`string`): Optional. Full ID of a pre-existing, empty staging group in the template subscription and region, dedicated to this actual template. Grants its identity Contributor only on that group. Mutually exclusive with stagingResourceGroupNamePrefix. Each new template requires a fresh pre-created group. Omit both staging properties for native IT_* staging. See docs/image-lifecycle.md.
    - Min length: 1
  - `storageAccountType` (`string`): Non-production image replica storage. Defaults to Standard_LRS for regional compatibility; choose Standard_ZRS where supported. Production promotion has separate replica/storage settings.
    - Allowed values: `Standard_LRS`, `Standard_ZRS`
  - `templateName` (`string`), required: Required. Image template prefix. Automatic named staging adds an eight-character generation suffix before the pinned AVM timestamp. The complete name must fit 64 characters: at most 35 prefix characters in automatic mode, otherwise 44. Use actual name/ID outputs.
    - Min length: 1
  - `validationSteps` (`array`): Native validators in execution order. Any failure blocks distribution; no override to publish a failed image is exposed.
    - `destination` (`string`)
    - `inline` (`array`)
    - `name` (`string`)
    - `runAsSystem` (`bool`)
    - `runElevated` (`bool`)
    - `scriptUri` (`string`)
    - `sha256Checksum` (`string`)
    - `sourceUri` (`string`)
    - `type` (`string`), required
      - Allowed values: `File`, `PowerShell`
    - `validExitCodes` (`array`)
  - `windowsVersion` (`string`): Windows release used in the preset-derived SKU. Defaults to "26h2".

### `location`

- Min length: 1

### `nonProductionGalleryResourceId`

- Min length: 1

### `resourceGroupImages`

- Min length: 1

### `tags`

- Default value: `{}`

- Properties:
  - `>Any_other_property<` (`string`)

## Outputs

| Name | Type | Description |
| :-- | :-- | :-- |
| `imageBuildProfiles` | `array` | Actual template names/IDs, selected staging group IDs (empty for native IT_*), identities, candidate definition IDs, trigger status and native run commands by profile. No pruning or production publication is performed. |
| `resourceGroupImagesResourceId` | `string` | Dedicated builder group ID. Galleries and image versions have independent ownership. |

## Cross-referenced Modules

| Symbolic Name | Path | Description |
| :-- | :-- | :-- |
| `imageBuilders` | `modules/image-builder.bicep` |  |
