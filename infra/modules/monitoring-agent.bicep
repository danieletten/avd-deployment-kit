metadata name = 'AVD Modern - Monitoring Agent (AMA + DCR)'
metadata description = 'Deploys the AVD Insights Data Collection Rule (performance counters + Windows event logs recommended for Azure Virtual Desktop Insights). The session hosts install the Azure Monitor Agent and associate with this DCR so AVD Insights workbooks light up.'

@description('Required. Name of the data collection rule.')
param dataCollectionRuleName string

@description('Required. Destination Log Analytics workspace ID. It must be in the same region as this DCR; another subscription also requires appropriate permissions.')
param logAnalyticsWorkspaceResourceId string

@description('Optional. DCR location, which must match the destination workspace region. Core supplies workload location.')
param location string = resourceGroup().location

@description('Optional. Tags applied to the data collection rule.')
param tags object = {}

var destinationName = 'avdInsightsLogAnalytics'

module dataCollectionRule 'br/public:avm/res/insights/data-collection-rule:0.11.0' = {
  name: take('avd-dcr-${uniqueString(dataCollectionRuleName)}', 64)
  params: {
    name: dataCollectionRuleName
    location: location
    tags: tags
    dataCollectionRuleProperties: {
      kind: 'Windows'
      description: 'AVD Insights settings'
      dataSources: {
        performanceCounters: [
          {
            name: 'perfCounterDataSource10'
            streams: [
              'Microsoft-Perf'
            ]
            samplingFrequencyInSeconds: 30
            counterSpecifiers: [
              '\\LogicalDisk(C:)\\Avg. Disk Queue Length'
              '\\LogicalDisk(C:)\\Current Disk Queue Length'
              '\\Memory\\Available Mbytes'
              '\\Memory\\Page Faults/sec'
              '\\Memory\\Pages/sec'
              '\\Memory\\% Committed Bytes In Use'
              '\\PhysicalDisk(*)\\Avg. Disk Queue Length'
              '\\PhysicalDisk(*)\\Avg. Disk sec/Read'
              '\\PhysicalDisk(*)\\Avg. Disk sec/Transfer'
              '\\PhysicalDisk(*)\\Avg. Disk sec/Write'
              '\\Processor Information(_Total)\\% Processor Time'
              '\\User Input Delay per Process(*)\\Max Input Delay'
              '\\User Input Delay per Session(*)\\Max Input Delay'
              '\\RemoteFX Network(*)\\Current TCP RTT'
              '\\RemoteFX Network(*)\\Current UDP Bandwidth'
            ]
          }
          {
            name: 'perfCounterDataSource30'
            streams: [
              'Microsoft-Perf'
            ]
            samplingFrequencyInSeconds: 60
            counterSpecifiers: [
              '\\LogicalDisk(C:)\\% Free Space'
              '\\LogicalDisk(C:)\\Avg. Disk sec/Transfer'
              '\\Terminal Services(*)\\Active Sessions'
              '\\Terminal Services(*)\\Inactive Sessions'
              '\\Terminal Services(*)\\Total Sessions'
            ]
          }
        ]
        windowsEventLogs: [
          {
            name: 'eventLogsDataSource'
            streams: [
              'Microsoft-Event'
            ]
            xPathQueries: [
              'Microsoft-Windows-TerminalServices-RemoteConnectionManager/Admin!*[System[(Level=2 or Level=3 or Level=4 or Level=0) ]]'
              'Microsoft-Windows-TerminalServices-LocalSessionManager/Operational!*[System[(Level=2 or Level=3 or Level=4 or Level=0)]]'
              'System!*'
              'Microsoft-FSLogix-Apps/Operational!*[System[(Level=2 or Level=3 or Level=4 or Level=0)]]'
              'Application!*[System[(Level=2 or Level=3)]]'
              'Microsoft-FSLogix-Apps/Admin!*[System[(Level=2 or Level=3 or Level=4 or Level=0)]]'
            ]
          }
        ]
      }
      destinations: {
        logAnalytics: [
          {
            name: destinationName
            workspaceResourceId: logAnalyticsWorkspaceResourceId
          }
        ]
      }
      dataFlows: [
        {
          streams: [
            'Microsoft-Perf'
            'Microsoft-Event'
          ]
          destinations: [
            destinationName
          ]
        }
      ]
    }
  }
}

@description('Resource ID of the AVD Insights data collection rule.')
output dataCollectionRuleResourceId string = dataCollectionRule.outputs.resourceId

@description('Name of the AVD Insights data collection rule.')
output dataCollectionRuleName string = dataCollectionRule.outputs.name
