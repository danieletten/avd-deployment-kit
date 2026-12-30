metadata name = 'AVD Modern - Management Plane'
metadata description = 'Deploys the AVD workspace, host pool and desktop application group using AVM resource modules from the public registry.'

import { managementPlaneConfig, tagsType, identityServiceProvider, identityConfig } from '../types.bicep'

@description('Required. Name of the AVD workspace.')
param workspaceName string

@description('Required. Name of the host pool.')
param hostPoolName string

@description('Required. Name of the desktop application group.')
param desktopApplicationGroupName string

@description('Required. Management plane configuration.')
param config managementPlaneConfig

@description('Identity provider used for session hosts.')
param identityProvider identityServiceProvider

@description('Required. Desktop access RBAC configuration.')
param rbac identityConfig

@description('Optional. Location for the management plane resources. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Log Analytics destination for diagnostic settings. Empty omits all diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Private endpoints for the host pool (connection sub-resource). Empty disables host pool private endpoints.')
param hostPoolPrivateEndpoints array = []

@description('Optional. Private endpoints for the workspace (feed / global sub-resources). Empty disables workspace private endpoints.')
param workspacePrivateEndpoints array = []

@description('Optional. Public network access for the host pool. Defaults to Enabled.')
param hostPoolPublicNetworkAccess string = 'Enabled'

@description('Optional. Public network access for the workspace. Null uses the AVM module default.')
param workspacePublicNetworkAccess string?

@description('Optional. Tags applied to all management plane resources.')
param tags tagsType = {}

var usersPrincipalId = rbac.?avdUsersGroupObjectId ?? ''
var desktopVirtualizationUserRoleId = '1d18fff3-a72a-46b5-b4a9-0b38a3cd7e63'

var diagnosticSettings = empty(logAnalyticsWorkspaceResourceId)
  ? null
  : [
      {
        name: 'avd-insights'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
      }
    ]

module hostPool 'br/public:avm/res/desktop-virtualization/host-pool:0.8.2' = {
  name: take('avd-hp-${uniqueString(hostPoolName)}', 64)
  params: {
    name: hostPoolName
    location: location
    hostPoolType: config.hostPoolType
    managementType: 'Standard'
    // AVM 0.8.2 emits registrationInfo: null; operator-issued tokens belong to Compute.
    tokenValidityLength: ''
    loadBalancerType: config.hostPoolType == 'Personal' ? 'Persistent' : config.loadBalancerType
    maxSessionLimit: config.maxSessionLimit
    personalDesktopAssignmentType: config.hostPoolType == 'Personal'
      ? (config.?personalDesktopAssignmentType ?? 'Automatic')
      : null
    startVMOnConnect: config.startVmOnConnect
    validationEnvironment: config.validationEnvironment
    customRdpProperty: config.?customRdpProperty ?? (identityProvider == 'EntraID' ? 'enablerdsaadauth:i:1' : '')
    preferredAppGroupType: 'Desktop'
    agentUpdate: config.?agentUpdate
    publicNetworkAccess: hostPoolPublicNetworkAccess
    privateEndpoints: empty(hostPoolPrivateEndpoints) ? null : hostPoolPrivateEndpoints
    diagnosticSettings: diagnosticSettings
    tags: tags
  }
}

module desktopApplicationGroup 'br/public:avm/res/desktop-virtualization/application-group:0.4.2' = {
  name: take('avd-dag-${uniqueString(desktopApplicationGroupName)}', 64)
  params: {
    name: desktopApplicationGroupName
    location: location
    applicationGroupType: 'Desktop'
    hostpoolName: hostPool.outputs.name
    roleAssignments: !empty(usersPrincipalId)
      ? [
          {
            name: guid(resourceId('Microsoft.DesktopVirtualization/applicationGroups', desktopApplicationGroupName), usersPrincipalId, desktopVirtualizationUserRoleId)
            roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', desktopVirtualizationUserRoleId)
            principalId: usersPrincipalId
            principalType: rbac.?principalType ?? 'Group'
            description: 'AVD users may see and launch the desktop application group.'
          }
        ]
      : []
    diagnosticSettings: diagnosticSettings
    tags: tags
  }
}

module workspace 'br/public:avm/res/desktop-virtualization/workspace:0.9.2' = {
  name: take('avd-ws-${uniqueString(workspaceName)}', 64)
  params: {
    name: workspaceName
    location: location
    friendlyName: config.workspaceFriendlyName
    applicationGroupReferences: [
      desktopApplicationGroup.outputs.resourceId
    ]
    publicNetworkAccess: workspacePublicNetworkAccess
    privateEndpoints: empty(workspacePrivateEndpoints) ? null : workspacePrivateEndpoints
    diagnosticSettings: diagnosticSettings
    tags: tags
  }
}

@description('Resource ID of the host pool.')
output hostPoolResourceId string = hostPool.outputs.resourceId

@description('Name of the host pool.')
output hostPoolName string = hostPool.outputs.name

@description('Resource ID of the AVD workspace.')
output workspaceResourceId string = workspace.outputs.resourceId

@description('Resource ID of the desktop application group.')
output desktopApplicationGroupResourceId string = desktopApplicationGroup.outputs.resourceId

@description('Roles assigned to the AVD users principal.')
output assignedUserRoles array = !empty(usersPrincipalId) ? ['Desktop Virtualization User'] : []
