metadata name = 'AVD - Independent Image Gallery'
metadata description = 'Regular subscription deployment for one workload-owned gallery and its workplace definitions. Does not own image templates or image versions.'

targetScope = 'subscription'

import { tagsType } from '../infra/types.bicep'
import { imageDefinitionConfig } from 'types.bicep'

@minLength(1)
@description('Required. Region of the gallery and its dedicated workload-owned group.')
param location string

@minLength(1)
@description('Required. Dedicated gallery group, distinct from builder, Core, platform and the other gallery destination.')
param resourceGroupImages string

@minLength(1)
@description('Required. Explicit gallery name; letters, numbers and underscores, no hyphens.')
param galleryName string

@allowed([
  'nonProduction'
  'production'
])
@description('Required. Release boundary. Image Builder only accepts a gallery tagged nonProduction.')
param imageStage string

@minLength(1)
@description('Required. Workplace definitions. Keep names and metadata identical across release stages.')
param imageDefinitions imageDefinitionConfig[]

@allowed([
  'CanNotDelete'
  'None'
])
@description('Optional. Inherited deletion protection for the gallery, definitions and versions. ReadOnly is deliberately not supported because it blocks publication.')
param lockKind string = 'CanNotDelete'

@description('Optional. Consumer tags. The imageStage ownership marker cannot be overridden.')
param tags tagsType = {}

resource galleryGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: resourceGroupImages
  location: location
  tags: union(tags, { imageStage: imageStage })
}

module gallery 'br/public:avm/res/compute/gallery:0.9.5' = {
  scope: galleryGroup
  name: 'avd-image-gallery'
  params: {
    name: galleryName
    location: location
    tags: union(tags, { imageStage: imageStage })
    lock: lockKind == 'None' ? null : { kind: 'CanNotDelete' }
    images: [
      for definition in imageDefinitions: {
        name: definition.name
        osType: 'Windows'
        osState: 'Generalized'
        securityType: 'TrustedLaunch'
        hyperVGeneration: 'V2'
        architecture: 'x64'
        diskControllerType: definition.diskControllerType
        allowUpdateImage: false
        identifier: {
          publisher: definition.publisher
          offer: definition.offer
          sku: definition.sku
        }
      }
    ]
  }
}

@description('Existing gallery ID to supply to the non-production builder, or use as the manual production promotion destination.')
output galleryResourceId string = gallery.outputs.resourceId

@description('Workplace image definition IDs. Image versions are created independently by builds or manual promotion.')
output imageDefinitionResourceIds array = gallery.outputs.imageResourceIds
