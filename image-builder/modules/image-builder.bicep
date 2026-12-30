targetScope = 'resourceGroup'

import { imageBuildConfig } from '../types.bicep'

@description('The image build configuration.')
param config imageBuildConfig

@description('Deployment generation seed forwarded unchanged by the subscription entrypoint.')
param generationId string

@description('Azure region for all resources.')
param location string

@description('Existing non-production gallery ID. The calling entrypoint checks the release-stage marker before granting distribution permissions.')
param nonProductionGalleryResourceId string

@description('Resource tags.')
param tags object = {}

var windowsVersion = toLower(config.?windowsVersion ?? '26h2')

var presetImages = {
  MultiSession: {
    publisher: 'microsoftwindowsdesktop'
    offer: 'windows-11'
    sku: 'win11-${windowsVersion}-avd'
  }
  MultiSessionM365: {
    publisher: 'microsoftwindowsdesktop'
    offer: 'office-365'
    sku: 'win11-${windowsVersion}-avd-m365'
  }
  Personal: {
    publisher: 'microsoftwindowsdesktop'
    offer: 'windows-11'
    sku: 'win11-${windowsVersion}-ent'
  }
}
var presetImage = presetImages[config.?imagePreset ?? 'MultiSession']

var baseImagePublisher = config.?baseImage.?publisher ?? presetImage.publisher
var baseImageOffer = config.?baseImage.?offer ?? presetImage.offer
var baseImageSku = config.?baseImage.?sku ?? presetImage.sku
var baseImageVersion = config.?baseImage.?version ?? 'latest'

var identityName = config.identityName
var imageDefinitionName = config.imageDefinitionName
var galleryIdParts = split(nonProductionGalleryResourceId, '/')
var stagingResourceGroupResourceId = config.?stagingResourceGroupResourceId
var stagingResourceGroupNamePrefix = config.?stagingResourceGroupNamePrefix
var suffix = take(uniqueString(subscription().subscriptionId, config.templateName, generationId), 8)
var templatePrefix = stagingResourceGroupNamePrefix != null ? '${config.templateName}-${suffix}' : config.templateName
var selectedStagingResourceGroupResourceId = stagingResourceGroupNamePrefix != null
  ? '/subscriptions/${subscription().subscriptionId}/resourceGroups/${stagingResourceGroupNamePrefix}-${suffix}'
  : stagingResourceGroupResourceId
var stagingPrefixCharacters = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_().-'
var invalidStagingPrefixCharacters = filter(
  range(0, length(stagingResourceGroupNamePrefix ?? '')),
  index => !contains(stagingPrefixCharacters, substring(stagingResourceGroupNamePrefix ?? '', index, 1))
)
var stagingResourceGroupIdParts = split(stagingResourceGroupResourceId ?? resourceGroup().id, '/')

var stagingConfigurationGuardReason = stagingResourceGroupNamePrefix != null && stagingResourceGroupResourceId != null
  ? 'staging_requires_either_stagingResourceGroupNamePrefix_or_stagingResourceGroupResourceId_not_both'
  : stagingResourceGroupNamePrefix != null && (empty(stagingResourceGroupNamePrefix) || length(stagingResourceGroupNamePrefix ?? '') > 81 || !empty(invalidStagingPrefixCharacters))
      ? 'stagingResourceGroupNamePrefix_requires_1_to_81_ASCII_letters_digits_underscores_periods_parentheses_or_hyphens'
      : length(templatePrefix) + 20 > 64
          ? 'image_template_name_exceeds_64_characters_including_AVM_timestamp'
          : 'resolved'

resource stagingResourceGroup 'Microsoft.Resources/resourceGroups@2025-04-01' existing = if (stagingResourceGroupResourceId != null) {
  scope: subscription()
  name: stagingResourceGroupIdParts[4]
}

var stagingGroupGuardReason = stagingResourceGroupResourceId == null
  ? 'resolved'
  : (toLower(stagingResourceGroupResourceId!) != toLower(stagingResourceGroup!.id)
      ? 'stagingResourceGroupResourceId_requires_a_full_resource_group_ID_in_the_template_subscription'
      : (toLower(stagingResourceGroup!.location) != toLower(location)
          ? 'staging_resource_group_must_exist_in_the_template_region'
          : 'resolved'))

resource galleryGroup 'Microsoft.Resources/resourceGroups@2025-04-01' existing = {
  scope: subscription(galleryIdParts[2])
  name: galleryIdParts[4]
}

resource gallery 'Microsoft.Compute/galleries@2026-03-03' existing = {
  scope: galleryGroup
  name: galleryIdParts[8]
}

resource imageDefinition 'Microsoft.Compute/galleries/images@2026-03-03' existing = {
  parent: gallery
  name: imageDefinitionName
}

var buildVmSize = config.?buildVmSize ?? 'Standard_D4s_v5'
var buildOsDiskSizeGb = config.?buildOsDiskSizeGb ?? 128
var buildTimeoutInMinutes = config.?buildTimeoutInMinutes ?? 0
var autoBuild = config.?autoBuild ?? false
var installWindowsUpdates = config.?installWindowsUpdates ?? true
// AIB requires the image-definition region among the replication targets.
var replicationRegions = union([location], config.?replicationRegions ?? [])

var scriptsVersion = config.?builtInScriptsVersion ?? '2024-03-27'
var scriptsBaseUri = 'https://raw.githubusercontent.com/Azure/RDS-Templates/master/CustomImageTemplateScripts/CustomImageTemplateScripts_${scriptsVersion}'

var avd = config.?avdBuiltInScripts ?? {}

var languagePacks = avd.?languagePacks ?? []
var languageCustomizer = empty(languagePacks)
  ? []
  : [
      {
        type: 'File'
        name: 'avd-installLanguagePacks-download'
        sourceUri: '${scriptsBaseUri}/InstallLanguagePacks.ps1'
        destination: 'C:\\AVDImage\\InstallLanguagePacks.ps1'
      }
      {
        type: 'PowerShell'
        name: 'avd-installLanguagePacks'
        runElevated: true
        runAsSystem: true
        inline: [
          'C:\\AVDImage\\InstallLanguagePacks.ps1 -LanguageList "${join(languagePacks, '","')}"'
        ]
      }
      {
        type: 'File'
        name: 'avd-setDefaultLanguage-download'
        sourceUri: '${scriptsBaseUri}/SetDefaultLang.ps1'
        destination: 'C:\\AVDImage\\SetDefaultLang.ps1'
      }
      {
        type: 'PowerShell'
        name: 'avd-setDefaultLanguage'
        runElevated: true
        runAsSystem: true
        inline: [
          'C:\\AVDImage\\SetDefaultLang.ps1 -Language "${first(languagePacks)}"'
        ]
      }
    ]

var timezoneCustomizer = (avd.?timezoneRedirection ?? false)
  ? [
      {
        type: 'PowerShell'
        name: 'avd-timezoneRedirection'
        runElevated: true
        runAsSystem: true
        scriptUri: '${scriptsBaseUri}/TimezoneRedirection.ps1'
      }
    ]
  : []

var multimediaRedirection = avd.?multimediaRedirection
var multimediaCustomizer = multimediaRedirection != null
  ? [
      {
        type: 'File'
        name: 'avd-multiMediaRedirection-download'
        sourceUri: '${scriptsBaseUri}/MultiMediaRedirection.ps1'
        destination: 'C:\\AVDImage\\MultiMediaRedirection.ps1'
      }
      {
        type: 'PowerShell'
        name: 'avd-multiMediaRedirection'
        runElevated: true
        runAsSystem: true
        inline: [
          'C:\\AVDImage\\MultiMediaRedirection.ps1 -VCRedistributableLink \'${replace(multimediaRedirection!.vcRedistributableLink, '\'', '\'\'')}\' -EnableEdge \'${toLower(string(multimediaRedirection!.enableEdge))}\' -EnableChrome \'${toLower(string(multimediaRedirection!.enableChrome))}\''
        ]
      }
    ]
  : []

var windowsOptimizations = avd.?windowsOptimizations ?? []
var optimizationCustomizer = empty(windowsOptimizations)
  ? []
  : [
      {
        type: 'File'
        name: 'avd-windowsOptimization-download'
        sourceUri: '${scriptsBaseUri}/WindowsOptimization.ps1'
        destination: 'C:\\AVDImage\\WindowsOptimization.ps1'
      }
      {
        type: 'PowerShell'
        name: 'avd-windowsOptimization'
        runElevated: true
        runAsSystem: true
        inline: [
          'C:\\AVDImage\\WindowsOptimization.ps1 -Optimizations "${join(windowsOptimizations, '","')}"'
        ]
      }
    ]

// Convenience mode only; an explicit native sequence is never extended.
var windowsUpdateCustomizer = installWindowsUpdates
  ? [
      {
        type: 'WindowsUpdate'
        searchCriteria: 'IsInstalled=0'
        filters: [
          'exclude:$_.Title -like \'*Preview*\''
          'include:$true'
        ]
        updateLimit: 40
      }
    ]
  : []

var customizationSteps = config.?customizeSteps ?? concat(
    languageCustomizer,
    timezoneCustomizer,
    multimediaCustomizer,
    optimizationCustomizer,
    windowsUpdateCustomizer
  )

var enableSourceImageTrigger = config.?rebuildOnNewSourceImage ?? false
var configurationGuardReason = config.?customizeSteps != null && (config.?avdBuiltInScripts != null || config.?installWindowsUpdates != null)
  ? 'customizeSteps_is_the_complete_sequence__remove_avdBuiltInScripts_and_installWindowsUpdates'
  : (enableSourceImageTrigger && (toLower(baseImageVersion) != 'latest' || config.?imageVersion != null)
      ? 'SourceImage_trigger_requires_source_latest_and_an_unpinned_target_version'
      : 'resolved')

var checkedTemplateName = { resolved: templatePrefix }[configurationGuardReason != 'resolved'
  ? configurationGuardReason
  : stagingConfigurationGuardReason]

module identity 'br/public:avm/res/managed-identity/user-assigned-identity:0.6.0' = {
  name: 'aib-identity-${uniqueString(identityName)}'
  params: {
    name: identityName
    location: location
    tags: tags
  }
}

module imageBuilderDistribution './image-builder-distribution.bicep' = {
  scope: galleryGroup
  name: 'aib-distribution-${uniqueString(identityName)}'
  params: {
    identityName: identityName
    principalId: identity.outputs.principalId
    roleName: config.?distributionRoleName ?? 'AVD Image Builder Distribution (${identityName})'
  }
}

module stagingGroupContributor 'br/public:avm/res/authorization/role-assignment/rg-scope:0.1.1' = if (stagingResourceGroupResourceId != null) {
  scope: stagingResourceGroup
  name: 'aib-staging-role-${uniqueString(identityName)}'
  params: {
    name: { resolved: guid(stagingResourceGroup!.id, identityName, 'b24988ac-6180-42a0-ab88-20f7382dd24c') }[stagingGroupGuardReason]
    roleDefinitionIdOrName: 'Contributor'
    principalId: identity.outputs.principalId
    principalType: 'ServicePrincipal'
    description: 'Image Builder temporary resources in the dedicated existing staging group only.'
  }
}

module imageTemplate 'br/public:avm/res/virtual-machine-images/image-template:0.6.1' = {
  name: 'aib-template-${uniqueString(config.templateName)}'
  params: {
    name: checkedTemplateName
    location: location
    tags: tags
    stagingResourceGroupResourceId: stagingResourceGroupResourceId != null
      ? { resolved: stagingResourceGroup!.id }[stagingGroupGuardReason]
      : selectedStagingResourceGroupResourceId
    managedIdentities: {
      userAssignedResourceIds: [
        identity.outputs.resourceId
      ]
    }
    imageSource: {
      type: 'PlatformImage'
      publisher: baseImagePublisher
      offer: baseImageOffer
      sku: baseImageSku
      version: baseImageVersion
    }
    customizationSteps: customizationSteps
    validationProcess: empty(config.?validationSteps ?? [])
      ? null
      : {
          continueDistributeOnFailure: false
          sourceValidationOnly: false
          inVMValidations: config.validationSteps!
        }
    optimizeVmBoot: (config.?optimizeVmBoot ?? true) ? 'Enabled' : 'Disabled'
    lock: (config.?lockKind ?? 'CanNotDelete') == 'None' ? null : { kind: 'CanNotDelete' }
    vnetConfig: config.?buildNetwork
    errorHandlingOnCustomizerError: 'cleanup'
    errorHandlingOnValidationError: 'cleanup'
    managedResourceTags: tags
    distributions: [
      union(
        {
          type: 'SharedImage'
          sharedImageGalleryImageDefinitionResourceId: imageDefinition.id
          artifactTags: config.?provenance != null
            ? union(
                {
                  imageDefinition: imageDefinitionName
                  workload: config.provenance!.workload
                  environment: tags.environment
                  sourceType: 'PlatformImage'
                  sourcePublisher: baseImagePublisher
                  sourceOffer: baseImageOffer
                  sourceSku: baseImageSku
                  sourceConfiguredVersion: baseImageVersion
                  aibTemplateNamePrefix: templatePrefix
                  aibTemplateResourceGroup: resourceGroup().name
                },
                config.?provenance.?sourceRevision != null
                  ? { sourceRevision: config.provenance!.sourceRevision! }
                  : {}
              )
            : null
          replicationRegions: replicationRegions
          runOutputName: '${imageDefinitionName}-runOutput'
          excludeFromLatest: config.?excludeFromLatest ?? true
          storageAccountType: config.?storageAccountType ?? 'Standard_LRS'
        },
        config.?imageVersion != null
          ? { sharedImageGalleryImageDefinitionTargetVersion: config.imageVersion! }
          : {}
      )
    ]
    vmSize: buildVmSize
    osDiskSizeGB: buildOsDiskSizeGb
    buildTimeoutInMinutes: buildTimeoutInMinutes
    autoRunState: autoBuild ? 'Enabled' : 'Disabled'
  }
  // Template submission requires staging permissions; autoRun also requires gallery permissions.
  dependsOn: [
    imageBuilderDistribution
    stagingGroupContributor
  ]
}

// AVM generates the template name; a nested deployment makes it available for the trigger's parent.
module sourceImageTrigger './image-builder-trigger.bicep' = if (enableSourceImageTrigger) {
  name: 'aib-trigger-${uniqueString(config.templateName)}'
  params: {
    imageTemplateName: imageTemplate.outputs.name
  }
}

@description('Resource ID of the dedicated Azure Image Builder identity.')
output identityResourceId string = identity.outputs.resourceId

@description('Candidate gallery image definition ID, not a deployable version ID. Configure Compute with the explicit gallery image version ID after a successful build and acceptance.')
output imageDefinitionResourceId string = imageDefinition.id

@description('Name of the image template.')
output imageTemplateName string = imageTemplate.outputs.name

@description('Actual template resource ID, including the suffix generated by the pinned AVM.')
output imageTemplateResourceId string = imageTemplate.outputs.resourceId

@description('Selected staging resource group ID. Empty for native IT_* staging because the service-generated ID is not available from the pinned AVM outputs.')
output stagingResourceGroupResourceId string = selectedStagingResourceGroupResourceId ?? ''

@description('PowerShell command to (re)build the image manually, e.g. for monthly Windows Update refreshes.')
output runThisCommand string = imageTemplate.outputs.runThisCommand

@description('Whether an explicitly requested native SourceImage trigger was registered.')
output sourceImageTriggerEnabled bool = enableSourceImageTrigger
