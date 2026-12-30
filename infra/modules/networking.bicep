metadata name = 'AVD Modern - Networking'
metadata description = 'Workload virtual network, subnets and NSGs in the Network group, using pinned AVM resource modules.'

import { networkConfig, tagsType } from '../types.bicep'

@description('Required. Networking configuration.')
param config networkConfig

@description('Optional. Location. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Log Analytics destination for diagnostic settings. Empty omits all diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Required. Name of the session host network security group.')
param networkSecurityGroupName string

@description('Optional. Tags applied to networking resources.')
param tags tagsType = {}

var nsgDiagnostics = empty(logAnalyticsWorkspaceResourceId)
  ? null
  : [
      {
        name: 'avd-nsg-diag'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
      }
    ]

// AVD reverse connect uses outbound 443; no additional inbound rules are needed.
module networkSecurityGroup 'br/public:avm/res/network/network-security-group:0.5.4' = {
  name: take('avd-nsg-${uniqueString(networkSecurityGroupName)}', 64)
  params: {
    name: networkSecurityGroupName
    location: location
    diagnosticSettings: nsgDiagnostics
    tags: tags
  }
}

module privateEndpointNsg 'br/public:avm/res/network/network-security-group:0.5.4' = if (config.?privateEndpointSubnet != null) {
  name: 'avd-pe-nsg'
  params: {
    name: trim(config.?privateEndpointNetworkSecurityGroupName ?? '')
    location: location
    diagnosticSettings: nsgDiagnostics
    tags: tags
  }
}

module virtualNetwork 'br/public:avm/res/network/virtual-network:0.11.0' = {
  name: 'avd-vnet'
  params: {
    name: config.vnetName!
    location: location
    addressPrefixes: config.addressPrefixes!
    subnets: union(
      [
        {
          name: config.sessionHostSubnet!.name
          addressPrefix: config.sessionHostSubnet!.addressPrefix
          networkSecurityGroupResourceId: networkSecurityGroup.outputs.resourceId
        }
      ],
      config.?privateEndpointSubnet != null
        ? [
            {
              name: config.privateEndpointSubnet!.name
              addressPrefix: config.privateEndpointSubnet!.addressPrefix
              networkSecurityGroupResourceId: privateEndpointNsg!.outputs.resourceId
            }
          ]
        : []
    )
    diagnosticSettings: empty(logAnalyticsWorkspaceResourceId)
      ? null
      : [
          {
            name: 'avd-vnet-diag'
            workspaceResourceId: logAnalyticsWorkspaceResourceId
          }
        ]
    tags: tags
  }
}

@description('Resource ID of the virtual network.')
output virtualNetworkResourceId string = virtualNetwork.outputs.resourceId

@description('Resource ID of the session host subnet.')
output sessionHostSubnetResourceId string = virtualNetwork.outputs.subnetResourceIds[0]

@description('Resource ID of the private endpoint subnet, when defined.')
output privateEndpointSubnetResourceId string = (config.?privateEndpointSubnet != null)
  ? virtualNetwork.outputs.subnetResourceIds[1]
  : ''
