metadata name = 'AVD - Autoscale subscription RBAC'
metadata description = 'Assigns the subscription-scoped Power On Off Contributor role required by AVD power-management autoscale.'

targetScope = 'subscription'

param avdServicePrincipalObjectId string

var roleDefinitionId = '40c5ff49-9181-41f8-ae61-143b0e78555e'

module powerAssignment 'br/public:avm/res/authorization/role-assignment/sub-scope:0.1.1' = {
  name: 'autoscale-power-rbac'
  params: {
    name: guid(subscription().id, avdServicePrincipalObjectId, roleDefinitionId)
    roleDefinitionIdOrName: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleDefinitionId)
    principalId: avdServicePrincipalObjectId
    principalType: 'ServicePrincipal'
    description: 'Azure Virtual Desktop may power session hosts on and off for autoscale and Start VM on Connect.'
  }
}
