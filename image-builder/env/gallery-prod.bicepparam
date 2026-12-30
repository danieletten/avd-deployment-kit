using '../gallery.bicep'

var workload = 'avd'
var stage = 'prod'
var region = 'neu'
var instance = '001'

param location = 'northeurope'
param resourceGroupImages = 'rg-${workload}-gallery-${stage}-${region}-${instance}'
param galleryName = 'gal_${workload}_${stage}_${region}_${instance}'
param imageStage = 'production'
param lockKind = 'CanNotDelete'

// Definition metadata must match non-production; no build identity gets access here.
// New definitions: verify the approved artifact supports both controllers first.
// Azure definition feature updates are disabled; review changes before deployment.
param imageDefinitions = [
  {
    name: 'avd-productivity'
    publisher: 'microsoftwindowsdesktop'
    offer: 'office-365'
    sku: 'win11-26h2-avd-m365'
    diskControllerType: 'SCSI, NVMe'
  }
  {
    name: 'avd-engineering'
    publisher: 'microsoftwindowsdesktop'
    offer: 'windows-11'
    sku: 'win11-26h2-avd'
    diskControllerType: 'SCSI, NVMe'
  }
]

param tags = {
  environment: stage
  costCenter: 'it'
  managedBy: 'bicep'
}
