metadata name = 'AVD Modern - Scaling Plan'
metadata description = 'Deploys the optional shared scaling plan. Activation requires an authorized Core update after independent Compute acceptance.'

import { managementPlaneConfig, tagsType } from '../types.bicep'

@description('Required. Name of the scaling plan.')
param scalingPlanName string

@description('Required. Resource ID of the host pool.')
param hostPoolResourceId string

@description('Required. Management plane configuration.')
param config managementPlaneConfig

@description('Optional. Location for the scaling plan. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Log Analytics destination for diagnostic settings. Empty omits all diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Tags applied to the scaling plan.')
param tags tagsType = {}

var diagnosticSettings = empty(logAnalyticsWorkspaceResourceId)
  ? null
  : [
      {
        name: 'avd-insights'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
      }
    ]

var rampDownLogoffMessage = 'You will be signed out in 30 minutes. Please save your work.'

var defaultPooledSchedules = [
  {
    name: 'Weekdays'
    daysOfWeek: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday']
    rampUpStartTime: { hour: 7, minute: 0 }
    rampUpLoadBalancingAlgorithm: 'BreadthFirst'
    rampUpMinimumHostsPct: 20
    rampUpCapacityThresholdPct: 60
    peakStartTime: { hour: 9, minute: 0 }
    peakLoadBalancingAlgorithm: 'BreadthFirst'
    rampDownStartTime: { hour: 18, minute: 0 }
    rampDownLoadBalancingAlgorithm: 'DepthFirst'
    rampDownMinimumHostsPct: 10
    rampDownCapacityThresholdPct: 90
    rampDownForceLogoffUsers: false
    rampDownWaitTimeMinutes: 30
    rampDownNotificationMessage: rampDownLogoffMessage
    rampDownStopHostsWhen: 'ZeroSessions'
    offPeakStartTime: { hour: 20, minute: 0 }
    offPeakLoadBalancingAlgorithm: 'DepthFirst'
  }
  {
    name: 'Weekend'
    daysOfWeek: ['Saturday', 'Sunday']
    rampUpStartTime: { hour: 8, minute: 0 }
    rampUpLoadBalancingAlgorithm: 'DepthFirst'
    rampUpMinimumHostsPct: 0
    rampUpCapacityThresholdPct: 90
    peakStartTime: { hour: 10, minute: 0 }
    peakLoadBalancingAlgorithm: 'DepthFirst'
    rampDownStartTime: { hour: 16, minute: 0 }
    rampDownLoadBalancingAlgorithm: 'DepthFirst'
    rampDownMinimumHostsPct: 0
    rampDownCapacityThresholdPct: 90
    rampDownForceLogoffUsers: false
    rampDownWaitTimeMinutes: 30
    rampDownNotificationMessage: rampDownLogoffMessage
    rampDownStopHostsWhen: 'ZeroSessions'
    offPeakStartTime: { hour: 18, minute: 0 }
    offPeakLoadBalancingAlgorithm: 'DepthFirst'
  }
]

var effectiveSchedules = config.?scalingPlanSchedules ?? defaultPooledSchedules

module scalingPlan 'br/public:avm/res/desktop-virtualization/scaling-plan:0.5.0' = {
  name: take('avd-sp-${uniqueString(scalingPlanName)}', 64)
  params: {
    name: scalingPlanName
    location: location
    hostPoolType: config.hostPoolType
    timeZone: config.?scalingPlanTimeZone ?? 'W. Europe Standard Time'
    schedules: effectiveSchedules
    exclusionTag: config.?scalingPlanExclusionTag
    hostPoolReferences: [
      {
        hostPoolResourceId: hostPoolResourceId
        scalingPlanEnabled: config.?scalingPlanEnabled ?? false
      }
    ]
    diagnosticSettings: diagnosticSettings
    tags: tags
  }
}
