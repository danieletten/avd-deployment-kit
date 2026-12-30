using '../gallery.bicep'

var workload = 'avd'
var stage = 'nonprod'
var region = 'swe'
var instance = '001'

param location = 'swedencentral'
param resourceGroupImages = 'rg-${workload}-gallery-${stage}-${region}-${instance}'
param galleryName = 'gal_${workload}_${stage}_${region}_${instance}'
param imageStage = 'nonProduction'
param lockKind = 'CanNotDelete'

// New definitions: verify the source's NVMe drivers and capability metadata first.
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
