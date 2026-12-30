metadata name = 'AVD Modern - Tags (output-only)'
metadata description = 'Resource-free tag composition for the AVD workloads. An exported function keeps resource-group tags start-time-known, avoiding nested-module output restrictions (BCP120).'

import { tagsType } from '../types.bicep'

@export()
@description('Merge tag defaults, then customer tags, then reserved workload/environment/identityProvider tags. Customers may override owner, managedBy and deploymentSource; reserved tags always win.')
func mergeTags(workload string, environment string, identityProvider string, additionalTags tagsType) object => union(
  {
    owner: 'platform-team'
    managedBy: 'avd-accelerator'
    deploymentSource: 'bicep'
  },
  additionalTags,
  {
    workload: workload
    environment: environment
    identityProvider: identityProvider
  }
)
