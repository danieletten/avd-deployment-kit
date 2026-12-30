metadata name = 'AVD Modern - Backup'
metadata description = '''Deploys a Recovery Services Vault (AVM recovery-services/vault) with a Trusted-Launch-compatible
Enhanced (V2) VM backup policy and an Azure File Share backup policy, then protects the FSLogix profiles share.
Personal session-host VMs are enrolled from the session-hosts module via the
VM module''s native backup parameters - Pooled hosts are never backed up (they are replaceable; user state lives in FSLogix).'''

import { backupRedundancy } from '../types.bicep'

@description('Required. Name of the Recovery Services Vault.')
param vaultName string

@description('Optional. Location for the vault. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Vault storage redundancy. Defaults to ZoneRedundant.')
param redundancy backupRedundancy = 'ZoneRedundant'

@description('Optional. Enable Cross Region Restore (only honoured with GeoRedundant). Defaults to false.')
param crossRegionRestore bool = false

@description('Optional. Soft-delete retention period for deleted backup data, in days. Defaults to 14.')
@minValue(14)
@maxValue(180)
param softDeleteRetentionDays int = 14

@description('Required. Name of the Enhanced (V2) VM backup policy.')
param vmPolicyName string

@description('Required. Name of the Azure File Share backup policy.')
param fileSharePolicyName string

@description('Optional. Local time the daily VM backup runs ("HH:mm", minutes 00 or 30). Defaults to 23:00.')
param vmBackupTime string = '23:00'

@description('Optional. Time zone for the VM backup schedule. Defaults to W. Europe Standard Time.')
param vmBackupTimeZone string = 'W. Europe Standard Time'

@description('Optional. Daily VM recovery-point retention in days. Defaults to 30.')
param vmDailyRetentionDays int = 30

@description('Optional. Weekly (Sunday) VM retention in weeks. 0 disables the weekly tier. Defaults to 0.')
param vmWeeklyRetentionWeeks int = 0

@description('Optional. Local time the daily file-share backup runs ("HH:mm", minutes 00 or 30). Defaults to 23:30.')
param fileShareBackupTime string = '23:30'

@description('Optional. Time zone for the file-share backup schedule. Defaults to W. Europe Standard Time.')
param fileShareBackupTimeZone string = 'W. Europe Standard Time'

@description('Optional. Daily file-share recovery-point retention in days. Defaults to 30.')
param fileShareDailyRetentionDays int = 30

@description('Optional. Weekly (Sunday) file-share retention in weeks. 0 disables the weekly tier. Defaults to 0.')
param fileShareWeeklyRetentionWeeks int = 0

@description('Optional. Protect the FSLogix profiles file share. Defaults to false.')
param protectFslogix bool = false

@description('Optional. Name of the FSLogix storage account whose file share is protected.')
param fslogixStorageAccountName string = ''

@description('Optional. Resource group of the FSLogix storage account. Defaults to this resource group.')
param fslogixStorageResourceGroup string = resourceGroup().name

@description('Required. Resolved FSLogix share name, shared with storage by the entrypoint.')
param fslogixShareName string

@description('Optional. Resource ID of a Log Analytics workspace for vault diagnostic settings. Empty disables diagnostics.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Tags applied to the vault.')
param tags object = {}

// Azure Backup requires a full datetime but interprets only its time in the policy's time zone.
var vmScheduleRunTimes = ['2024-01-01T${vmBackupTime}:00Z']
var fileShareScheduleRunTimes = ['2024-01-01T${fileShareBackupTime}:00Z']

var vmWeeklyRetention = vmWeeklyRetentionWeeks > 0
  ? {
      weeklySchedule: {
        daysOfTheWeek: ['Sunday']
        retentionTimes: vmScheduleRunTimes
        retentionDuration: {
          count: vmWeeklyRetentionWeeks
          durationType: 'Weeks'
        }
      }
    }
  : {}

var fileShareWeeklyRetention = fileShareWeeklyRetentionWeeks > 0
  ? {
      weeklySchedule: {
        daysOfTheWeek: ['Sunday']
        retentionTimes: fileShareScheduleRunTimes
        retentionDuration: {
          count: fileShareWeeklyRetentionWeeks
          durationType: 'Weeks'
        }
      }
    }
  : {}

// Trusted Launch VMs require an Enhanced (V2) backup policy.
var vmBackupPolicy = {
  name: vmPolicyName
  properties: {
    backupManagementType: 'AzureIaasVM'
    policyType: 'V2'
    instantRpRetentionRangeInDays: 2
    schedulePolicy: {
      schedulePolicyType: 'SimpleSchedulePolicyV2'
      scheduleRunFrequency: 'Daily'
      dailySchedule: {
        scheduleRunTimes: vmScheduleRunTimes
      }
    }
    retentionPolicy: union(
      {
        retentionPolicyType: 'LongTermRetentionPolicy'
        dailySchedule: {
          retentionTimes: vmScheduleRunTimes
          retentionDuration: {
            count: vmDailyRetentionDays
            durationType: 'Days'
          }
        }
      },
      vmWeeklyRetention
    )
    timeZone: vmBackupTimeZone
  }
}

var fileShareBackupPolicy = {
  name: fileSharePolicyName
  properties: {
    backupManagementType: 'AzureStorage'
    workLoadType: 'AzureFileShare'
    schedulePolicy: {
      schedulePolicyType: 'SimpleSchedulePolicy'
      scheduleRunFrequency: 'Daily'
      scheduleRunTimes: fileShareScheduleRunTimes
    }
    retentionPolicy: union(
      {
        retentionPolicyType: 'LongTermRetentionPolicy'
        dailySchedule: {
          retentionTimes: fileShareScheduleRunTimes
          retentionDuration: {
            count: fileShareDailyRetentionDays
            durationType: 'Days'
          }
        }
      },
      fileShareWeeklyRetention
    )
    timeZone: fileShareBackupTimeZone
  }
}

// Cross Region Restore is accepted only with GeoRedundant vault storage.
var redundancySettings = redundancy == 'GeoRedundant'
  ? {
      standardTierStorageRedundancy: 'GeoRedundant'
      crossRegionRestore: crossRegionRestore ? 'Enabled' : 'Disabled'
    }
  : (redundancy == 'ZoneRedundant'
    ? { standardTierStorageRedundancy: 'ZoneRedundant' }
    : { standardTierStorageRedundancy: 'LocallyRedundant' })

module vault 'br/public:avm/res/recovery-services/vault:0.14.0' = {
  name: take('avd-rsv-${uniqueString(vaultName)}', 64)
  params: {
    name: vaultName
    location: location
    redundancySettings: redundancySettings
    softDeleteSettings: {
      softDeleteState: 'AlwaysON'
      enhancedSecurityState: 'AlwaysON'
      softDeleteRetentionPeriodInDays: softDeleteRetentionDays
    }
    backupPolicies: [
      vmBackupPolicy
      fileShareBackupPolicy
    ]
    diagnosticSettings: empty(logAnalyticsWorkspaceResourceId)
      ? null
      : [
          {
            workspaceResourceId: logAnalyticsWorkspaceResourceId
          }
        ]
    tags: tags
  }
}

// Container and protected-item names follow Azure Backup's fixed naming convention.
var fslogixContainerName = 'storagecontainer;Storage;${fslogixStorageResourceGroup};${fslogixStorageAccountName}'

resource fslogixProtectionContainer 'Microsoft.RecoveryServices/vaults/backupFabrics/protectionContainers@2026-11-01' = if (protectFslogix) {
  name: '${vaultName}/Azure/${fslogixContainerName}'
  properties: {
    backupManagementType: 'AzureStorage'
    containerType: 'StorageContainer'
    sourceResourceId: resourceId(fslogixStorageResourceGroup, 'Microsoft.Storage/storageAccounts', fslogixStorageAccountName)
  }
  dependsOn: [
    vault
  ]
}

module fslogixProtectedItem 'br/public:avm/res/recovery-services/vault/backup-fabric/protection-container/protected-item:0.1.1' = if (protectFslogix) {
  name: 'fslogix-backup-protection'
  params: {
    name: 'AzureFileShare;${fslogixShareName}'
    protectionContainerName: fslogixContainerName
    recoveryVaultName: vaultName
    location: location
    protectedItemType: 'AzureFileShareProtectedItem'
    sourceResourceId: resourceId(fslogixStorageResourceGroup, 'Microsoft.Storage/storageAccounts', fslogixStorageAccountName)
    policyName: fileSharePolicyName
  }
  dependsOn: [
    fslogixProtectionContainer
  ]
}

@description('Name of the Recovery Services Vault.')
output vaultName string = vaultName

@description('Resource ID of the Recovery Services Vault.')
output vaultResourceId string = vault.outputs.resourceId

@description('Name of the Enhanced (V2) VM backup policy (enroll Personal VMs into this).')
output vmPolicyName string = vmPolicyName

@description('Full ID of the Enhanced VM backup policy for independent Personal Compute enrollment.')
output vmPolicyResourceId string = '${vault.outputs.resourceId}/backupPolicies/${vmPolicyName}'

@description('Name of the Azure File Share backup policy.')
output fileSharePolicyName string = fileSharePolicyName
