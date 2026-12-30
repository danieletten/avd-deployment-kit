metadata name = 'AVD Modern - Monitoring'
metadata description = 'Deploys the Log Analytics workspace used by AVD Insights and diagnostic settings.'

@description('Required. Name of the Log Analytics workspace.')
param workspaceName string

@description('Optional. Location for the workspace. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Retention in days for the workspace.')
@minValue(30)
@maxValue(730)
param retentionInDays int = 90

@description('Optional. Daily ingestion cap in GB as a string. "-1" disables the cap.')
param dailyQuotaGb string = '-1'

@description('Optional. Tags applied to the workspace.')
param tags object = {}

module logAnalytics 'br/public:avm/res/operational-insights/workspace:0.16.2' = {
  name: take('avd-law-${uniqueString(workspaceName, location)}', 64)
  params: {
    name: workspaceName
    location: location
    dataRetention: retentionInDays
    dailyQuotaGb: dailyQuotaGb
    tags: tags
  }
}

@description('Resource ID of the Log Analytics workspace.')
output workspaceResourceId string = logAnalytics.outputs.resourceId

@description('Name of the Log Analytics workspace.')
output workspaceName string = logAnalytics.outputs.name
