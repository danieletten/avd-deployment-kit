metadata name = 'AVD - Standalone Image Builder'
metadata description = 'Regular subscription deployment of non-production image profiles. References a separately owned non-production gallery; never owns galleries or image versions.'

targetScope = 'subscription'

import { environmentType, identityServiceProvider, tagsType } from '../infra/types.bicep'
import { imageBuildConfig } from 'types.bicep'
import { mergeTags } from '../infra/modules/tags.bicep'

@description('Required. Environment tag for the builder, not an AVD Core dependency.')
param environment environmentType

@minLength(1)
@description('Required. Region of the builder group and image templates.')
param location string

@minLength(1)
@description('Required. Dedicated workload-owned builder group, distinct from both gallery groups, Core and platform destinations.')
param resourceGroupImages string

@minLength(1)
@description('Required. Full ID of the separately deployed non-production gallery in this subscription. Must have imageStage=nonProduction.')
param nonProductionGalleryResourceId string

@minLength(1)
@description('Required. Workplace build profiles. Each has its own identity, template and existing gallery definition.')
param imageBuilds imageBuildConfig[]

@description('Optional. Generation seed for new image templates. Automatically generated for each deployment; specify a fixed value when a reproducible what-if/deployment pair is required.')
param generationId string = newGuid()

@description('Optional. Identity-provider tag metadata only.')
param identityProvider identityServiceProvider = 'EntraID'

@description('Optional. Consumer tags.')
param tags tagsType = {}

var galleryIdParts = split(nonProductionGalleryResourceId, '/')
var stagingResourceGroupIds = map(
  filter(
    imageBuilds,
    profile => profile.?stagingResourceGroupResourceId != null || profile.?stagingResourceGroupNamePrefix != null
  ),
  profile =>
    toLower(profile.?stagingResourceGroupNamePrefix != null
      ? '/subscriptions/${subscription().subscriptionId}/resourceGroups/${profile.stagingResourceGroupNamePrefix!}-${take(uniqueString(subscription().subscriptionId, profile.templateName, generationId), 8)}'
      : profile.stagingResourceGroupResourceId!)
)

resource nonProductionGallery 'Microsoft.Compute/galleries@2026-03-03' existing = {
  scope: resourceGroup(galleryIdParts[2], galleryIdParts[4])
  name: galleryIdParts[8]
}

var configurationGuardReason = !empty(filter(
    imageBuilds,
    profile => profile.?stagingResourceGroupResourceId != null && profile.?stagingResourceGroupNamePrefix != null
  ))
  ? 'staging_requires_either_stagingResourceGroupNamePrefix_or_stagingResourceGroupResourceId_not_both'
  : toLower(galleryIdParts[2]) != toLower(subscription().subscriptionId)
      ? 'nonProductionGallery_must_be_in_the_builder_subscription'
      : (length(union(stagingResourceGroupIds, [])) != length(stagingResourceGroupIds)
        ? 'imageBuilds_require_a_dedicated_staging_resource_group_per_actual_template'
        : (toLower(galleryIdParts[4]) == toLower(resourceGroupImages)
          ? 'builder_and_gallery_require_distinct_resource_groups'
          : (length(union(map(imageBuilds, profile => toLower(profile.identityName)), [])) != length(imageBuilds)
            ? 'imageBuilds_require_unique_identity_names'
            : (length(union(map(imageBuilds, profile => toLower(profile.templateName)), [])) != length(imageBuilds)
              ? 'imageBuilds_require_unique_template_names'
              : (length(union(map(imageBuilds, profile => toLower(profile.imageDefinitionName)), [])) != length(imageBuilds)
                ? 'imageBuilds_require_unique_image_definition_names'
                : 'resolved')))))

var builderGroupName = { resolved: resourceGroupImages }[configurationGuardReason]
var checkedGalleryResourceId = {
  nonProduction: nonProductionGalleryResourceId
}[nonProductionGallery.tags.?imageStage ?? 'gallery_requires_imageStage_nonProduction']

var imageBuilderTags = union(
  mergeTags('avd', environment, identityProvider, tags),
  {
    workload: 'azure-image-builder'
    purpose: 'AVD non-production image builds'
    lifecycle: 'image-build'
    securityNotice: 'Runs elevated image customization scripts via Azure Image Builder (Packer)'
  }
)

resource builderGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  #disable-next-line use-stable-resource-identifiers
  name: builderGroupName
  location: location
  tags: imageBuilderTags
}

module imageBuilders 'modules/image-builder.bicep' = [
  for profile in imageBuilds: {
    scope: builderGroup
    name: 'aib-${uniqueString(profile.templateName)}'
    params: {
      config: profile
      generationId: generationId
      nonProductionGalleryResourceId: checkedGalleryResourceId
      location: location
      tags: imageBuilderTags
    }
  }
]

@description('Dedicated builder group ID. Galleries and image versions have independent ownership.')
output resourceGroupImagesResourceId string = builderGroup.id

@description('Actual template names/IDs, selected staging group IDs (empty for native IT_*), identities, candidate definition IDs, trigger status and native run commands by profile. No pruning or production publication is performed.')
output imageBuildProfiles array = [
  for (profile, i) in imageBuilds: {
    imageDefinitionName: profile.imageDefinitionName
    imageDefinitionResourceId: imageBuilders[i].outputs.imageDefinitionResourceId
    identityResourceId: imageBuilders[i].outputs.identityResourceId
    imageTemplateName: imageBuilders[i].outputs.imageTemplateName
    imageTemplateResourceId: imageBuilders[i].outputs.imageTemplateResourceId
    stagingResourceGroupResourceId: imageBuilders[i].outputs.stagingResourceGroupResourceId
    runCommand: imageBuilders[i].outputs.runThisCommand
    sourceImageTriggerEnabled: imageBuilders[i].outputs.sourceImageTriggerEnabled
  }
]
