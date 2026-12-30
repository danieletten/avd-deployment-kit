metadata name = 'AVD Modern - Service Principal power RBAC'
metadata description = 'Grants Compute-group Power On Contributor for Start VM on Connect without autoscale.'

@description('Required. Object ID of the "Azure Virtual Desktop" enterprise application service principal (app ID 9cdead84-a844-4324-93f2-b2e6bb768d07).')
param avdServicePrincipalObjectId string

var roleDefinitionId = '489581de-a3bd-480d-9518-53dea7416b33'

module startVmAssignment 'br/public:avm/res/authorization/role-assignment/rg-scope:0.1.1' = {
  name: 'start-vm-rbac'
  params: {
    name: guid(resourceGroup().id, avdServicePrincipalObjectId, roleDefinitionId)
    roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleDefinitionId)
    principalId: avdServicePrincipalObjectId
    principalType: 'ServicePrincipal'
    description: 'Azure Virtual Desktop service may power on session hosts for Start VM on Connect.'
  }
}

@description('The role assigned to the AVD service principal.')
output assignedRole string = 'Desktop Virtualization Power On Contributor'
