metadata name = 'AVD Modern - Compute Identity / RBAC'
metadata description = 'Assigns VM login at the Compute resource group scope using the AVM Authorization module.'

import { identityConfig, identityServiceProvider } from '../types.bicep'

@description('Required. Identity / RBAC configuration.')
param config identityConfig

@description('Required. Identity provider of the deployment, used to decide whether VM login applies.')
param identityProvider identityServiceProvider

var usersPrincipalId = config.?avdUsersGroupObjectId ?? ''
var virtualMachineUserLoginRoleId = 'fb879df8-f326-4884-b1cf-06f3ad86be52'
var assignVmLogin = !empty(usersPrincipalId) && config.assignVmUserLogin && identityProvider == 'EntraID'

module vmLoginAssignment 'br/public:avm/res/authorization/role-assignment/rg-scope:0.1.1' = if (assignVmLogin) {
  name: 'avd-vm-login-rbac'
  params: {
    name: guid(resourceGroup().id, usersPrincipalId, virtualMachineUserLoginRoleId)
    roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', virtualMachineUserLoginRoleId)
    principalId: usersPrincipalId
    principalType: config.?principalType ?? 'Group'
    description: 'AVD users may sign in to Entra ID-joined session hosts.'
  }
}

@description('Roles assigned to the AVD users principal.')
output assignedUserRoles array = assignVmLogin ? ['Virtual Machine User Login'] : []
