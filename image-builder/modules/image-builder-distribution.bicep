@description('Required. Identity name used for deterministic role definition and assignment IDs.')
param identityName string

@description('Required. Dedicated non-production image-building identity principal ID.')
param principalId string

@description('Required. Explicit custom role display name.')
param roleName string

// One gallery per dedicated group bounds the documented distribution permissions.
resource distributionRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(resourceGroup().id, identityName, 'avd-image-builder-distribution')
  properties: {
    roleName: roleName
    description: 'Image distribution only, limited to the dedicated non-production gallery group. No production access.'
    type: 'CustomRole'
    assignableScopes: [resourceGroup().id]
    permissions: [
      {
        actions: [
          'Microsoft.Compute/galleries/read'
          'Microsoft.Compute/galleries/images/read'
          'Microsoft.Compute/galleries/images/versions/read'
          'Microsoft.Compute/galleries/images/versions/write'
          'Microsoft.Compute/images/read'
          'Microsoft.Compute/images/write'
          'Microsoft.Compute/images/delete'
        ]
        notActions: []
        dataActions: []
        notDataActions: []
      }
    ]
  }
}

module assignment 'br/public:avm/res/authorization/role-assignment/rg-scope:0.1.1' = {
  name: 'aib-role-${uniqueString(identityName)}'
  params: {
    name: guid(resourceGroup().id, identityName, distributionRole.id)
    roleDefinitionIdOrName: distributionRole.id
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}
