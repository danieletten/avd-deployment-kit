# AVD - Independent Image Gallery

Regular subscription deployment for one workload-owned gallery and its workplace definitions. Does not own image templates or image versions.

## Navigation

- [Resource Types](#resource-types)
- [Parameters](#parameters)
- [Outputs](#outputs)
- [Cross-referenced Modules](#cross-referenced-modules)

## Resource Types

| Resource Type | Existing |
| :-- | :-- |
| `Microsoft.Resources/resourceGroups@2025-04-01` | No |

## Parameters

| Name | Type | Required | Description |
| :-- | :-- | :-- | :-- |
| `galleryName` | `string` | Yes | Required. Explicit gallery name; letters, numbers and underscores, no hyphens. |
| `imageDefinitions` | `array` | Yes | Required. Workplace definitions. Keep names and metadata identical across release stages. |
| `imageStage` | `string` | Yes | Required. Release boundary. Image Builder only accepts a gallery tagged nonProduction. |
| `location` | `string` | Yes | Required. Region of the gallery and its dedicated workload-owned group. |
| `lockKind` | `string` | No | Optional. Inherited deletion protection for the gallery, definitions and versions. ReadOnly is deliberately not supported because it blocks publication. |
| `resourceGroupImages` | `string` | Yes | Required. Dedicated gallery group, distinct from builder, Core, platform and the other gallery destination. |
| `tags` | `object` | No | Optional. Consumer tags. The imageStage ownership marker cannot be overridden. |

### `galleryName`

- Min length: 1

### `imageDefinitions`

- Min length: 1

- Properties:
  - `diskControllerType` (`string`), required: Required. OS disk controller capability. Use "SCSI, NVMe" only after verifying source drivers and capability metadata; "SCSI" for SCSI-only sources. Existing Azure definition feature updates are not enabled here.
    - Allowed values: `SCSI`, `SCSI, NVMe`
  - `name` (`string`), required
    - Min length: 1
  - `offer` (`string`), required
    - Min length: 1
  - `publisher` (`string`), required
    - Min length: 1
  - `sku` (`string`), required
    - Min length: 1

### `imageStage`

- Allowed values: `nonProduction`, `production`

### `location`

- Min length: 1

### `lockKind`

- Default value: `'CanNotDelete'`

- Allowed values: `CanNotDelete`, `None`

### `resourceGroupImages`

- Min length: 1

### `tags`

- Default value: `{}`

- Properties:
  - `>Any_other_property<` (`string`)

## Outputs

| Name | Type | Description |
| :-- | :-- | :-- |
| `galleryResourceId` | `string` | Existing gallery ID to supply to the non-production builder, or use as the manual production promotion destination. |
| `imageDefinitionResourceIds` | `array` | Workplace image definition IDs. Image versions are created independently by builds or manual promotion. |

## Cross-referenced Modules

| Symbolic Name | Path | Description |
| :-- | :-- | :-- |
| `gallery` | `br/public:avm/res/compute/gallery:0.9.5` | This module deploys an Azure Compute Gallery (formerly known as Shared Image Gallery). |
