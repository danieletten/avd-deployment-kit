metadata name = 'AVD Modern - Session Hosts'
metadata description = 'Deploys AVD session host VMs using the AVM compute/virtual-machine module. Supports Entra ID join or AD/Entra DS domain join, Trusted Launch, encryption at host, and native host pool agent registration.'

import { sessionHostConfig } from '../types.bicep'
import { identityServiceProvider } from '../../infra/types.bicep'

@description('Required. Session host configuration.')
param config sessionHostConfig

@description('Required. Identity provider, determines Entra ID join vs domain join.')
param identityProvider identityServiceProvider

@description('Optional. Explicit managed FSLogix share UNC path. Empty deliberately omits bootstrap.')
param profilesShareUncPath string = ''

@description('Required. Resource ID of the subnet the session host NICs are placed in.')
param subnetResourceId string

@description('Required. Name of the host pool the session hosts register with.')
param hostPoolName string

@description('Required. Host pool registration token.')
@secure()
param hostPoolRegistrationToken string

@description('Required. Local administrator password for the session hosts.')
@secure()
param localAdminPassword string

@description('Optional. Password of the domain join account (required for domain-joined identity providers).')
@secure()
param domainJoinPassword string = ''

@description('Optional. Resource ID of a Disk Encryption Set used to encrypt the OS disks with a customer-managed key. Empty disables customer-key encryption.')
param diskEncryptionSetResourceId string = ''

@description('Optional. Resource ID of the AVD Insights Data Collection Rule. When set, the Azure Monitor Agent is installed and associated with this DCR. Empty disables AMA.')
param dataCollectionRuleResourceId string = ''

@description('Optional. Name of a Recovery Services Vault to enroll the session hosts into Azure Backup. Empty (default) disables VM backup. Only used for Personal host pools (Pooled hosts are replaceable and never backed up).')
param backupVaultName string = ''

@description('Optional. Resource group of the Recovery Services Vault. Defaults to the session host resource group.')
param backupVaultResourceGroup string = resourceGroup().name

@description('Optional. Name of the (Enhanced/V2) VM backup policy in the vault. Required when backupVaultName is set.')
param backupPolicyName string = ''

@description('Optional. Location for the session hosts. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Tags applied to the session hosts.')
param tags object = {}

var isEntraIdJoin = identityProvider == 'EntraID'
var isDomainJoin = identityProvider == 'ADDS' || identityProvider == 'EntraIDKerberos' || identityProvider == 'EntraDS'
#disable-next-line no-hardcoded-env-urls // The pinned Microsoft portal artifact is part of the public-cloud contract.
var defaultAgentModulesUrl = 'https://wvdportalstorageblob.blob.core.windows.net/galleryartifacts/Configuration_1.0.03419.1309.zip'
var agentModulesUrl = config.?agent.?modulesUrl ?? defaultAgentModulesUrl
var useAgentDownloadEndpoint = config.?agent.?useAgentDownloadEndpoint ?? true

var monitoringAgentConfig = empty(dataCollectionRuleResourceId)
  ? {
      enabled: false
      dataCollectionRuleAssociations: []
    }
  : {
      enabled: true
      dataCollectionRuleAssociations: [
        {
          name: 'avd-insights-dcra'
          dataCollectionRuleResourceId: dataCollectionRuleResourceId
        }
      ]
    }

var securityType = config.?securityType ?? 'TrustedLaunch'
var isTrustedLaunch = securityType == 'TrustedLaunch'

var zones = config.?availabilityZones ?? []

var startIndex = config.?vmStartIndex ?? 0

var imageReference = !empty(config.image.?resourceId ?? '')
  ? {
      id: config.image.?resourceId
    }
  : {
      publisher: config.image.?publisher ?? ''
      offer: config.image.?offer ?? ''
      sku: config.image.?sku ?? ''
      version: config.image.?version ?? 'latest'
    }

// Microsoft Intune MDM application ID used by the Entra join extension.
var mdmId = '0000000a-0000-0000-c000-000000000000'

// UTF-8 payloads keep PowerShell quoting independent of script contents and the UNC path.
var fslogixBootstrapCommand = format(
  'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$ErrorActionPreference = \'Stop\'; & ([scriptblock]::Create([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(\'{0}\')))) -ProfilesShareUncPath ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(\'{1}\'))) -EnableEntraKerberos {2}"',
  base64(loadTextContent('../scripts/configure-fslogix.ps1')),
  base64(profilesShareUncPath),
  isEntraIdJoin ? '$true' : '$false'
)

module sessionHost 'br/public:avm/res/compute/virtual-machine:0.23.0' = [
  for i in range(0, config.count): {
    name: take('avd-sh-${startIndex + i}-${uniqueString(hostPoolName, config.namePrefix)}', 64)
    params: {
      name: '${config.namePrefix}-${padLeft(string(startIndex + i), 2, '0')}'
      computerName: '${config.namePrefix}-${padLeft(string(startIndex + i), 2, '0')}'
      location: location
      osType: 'Windows'
      vmSize: config.vmSize
      availabilityZone: empty(zones) ? -1 : zones[(startIndex + i) % length(zones)]
      adminUsername: config.localAdminUsername
      adminPassword: localAdminPassword
      imageReference: imageReference
      diskControllerType: config.?diskControllerType
      osDisk: {
        name: '${config.namePrefix}-${padLeft(string(startIndex + i), 2, '0')}-osdisk'
        diskSizeGB: config.?osDiskSizeGb ?? 128
        managedDisk: union(
          {
            storageAccountType: config.osDiskType
          },
          empty(diskEncryptionSetResourceId)
            ? {}
            : {
                diskEncryptionSetResourceId: diskEncryptionSetResourceId
              }
        )
      }
      nicConfigurations: [
        {
          name: '${config.namePrefix}-${padLeft(string(startIndex + i), 2, '0')}-nic'
          ipConfigurations: [
            {
              name: 'ipconfig01'
              subnetResourceId: subnetResourceId
            }
          ]
        }
      ]
      managedIdentities: {
        systemAssigned: true
      }
      securityType: securityType
      secureBootEnabled: isTrustedLaunch
      vTpmEnabled: isTrustedLaunch
      encryptionAtHost: config.encryptionAtHost
      bootDiagnostics: true
      extensionAadJoinConfig: {
        enabled: isEntraIdJoin
        ...(isEntraIdJoin && config.intuneEnrollment
          ? {
              settings: {
                mdmId: mdmId
              }
            }
          : {})
      }
      extensionDomainJoinConfig: isDomainJoin
        ? {
            enabled: true
            name: 'DomainJoin'
            domainName: config.domain!.domainName
            user: config.domain!.domainJoinUsername
            ouPath: config.domain!.?organizationalUnitPath ?? ''
          }
        : {
            enabled: false
          }
      extensionDomainJoinPassword: domainJoinPassword
      extensionCustomScriptConfig: empty(profilesShareUncPath)
        ? null
        : {
            name: 'FSLogixBootstrap'
            typeHandlerVersion: '1.10'
            supressFailures: false
            settings: {
              commandToExecute: fslogixBootstrapCommand
            }
          }
      extensionMonitoringAgentConfig: monitoringAgentConfig
      backupVaultName: backupVaultName
      backupVaultResourceGroup: backupVaultResourceGroup
      backupPolicyName: empty(backupPolicyName) ? 'DefaultPolicy' : backupPolicyName
      tags: tags
    }
  }
]

module hostPoolRegistration 'br/public:avm/res/compute/virtual-machine/extension:0.1.0' = [
  for i in range(0, config.count): {
    name: take('avd-sh-registration-${startIndex + i}-${uniqueString(hostPoolName, config.namePrefix)}', 64)
    params: {
      virtualMachineName: sessionHost[i].outputs.name
      name: 'HostPoolRegistration'
      location: location
      publisher: 'Microsoft.PowerShell'
      type: 'DSC'
      typeHandlerVersion: '2.77'
      autoUpgradeMinorVersion: true
      enableAutomaticUpgrade: false
      enableTelemetry: false
      settings: {
        modulesUrl: agentModulesUrl
        configurationFunction: 'Configuration.ps1\\AddSessionHost'
        properties: {
          HostPoolName: hostPoolName
          AadJoin: isEntraIdJoin
          UseAgentDownloadEndpoint: useAgentDownloadEndpoint
        }
      }
      protectedSettings: {
        properties: {
          registrationInfoToken: hostPoolRegistrationToken
        }
      }
      tags: tags
    }
  }
]

@description('Resource IDs of the deployed session hosts.')
output sessionHostResourceIds array = [for i in range(0, config.count): sessionHost[i].outputs.resourceId]

@description('Names of the deployed session hosts.')
output sessionHostNames array = [for i in range(0, config.count): sessionHost[i].outputs.name]
