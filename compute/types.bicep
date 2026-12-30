metadata name = 'AVD Modern - Compute Types'
metadata description = 'VM-specific contracts for independently managed session-host batches.'

import { imageReferenceConfig } from '../infra/types.bicep'

@export()
@description('OS disk storage account types suitable for AVD session hosts.')
type osDiskStorageType = 'Premium_LRS' | 'Premium_ZRS' | 'StandardSSD_LRS' | 'StandardSSD_ZRS' | 'Standard_LRS'

@export()
@description('Session host VM security type.')
type vmSecurityType = 'TrustedLaunch' | 'ConfidentialVM' | 'Standard'

@export()
@description('Domain join settings for ADDS, EntraIDKerberos or EntraDS.')
type domainJoinConfig = {
  @minLength(1)
  @description('FQDN of the domain to join, e.g. corp.contoso.com.')
  domainName: string

  @minLength(1)
  @description('UPN of the domain join account.')
  domainJoinUsername: string

  @description('Optional OU distinguished name. Empty uses the default computer container.')
  organizationalUnitPath: string?
}

@export()
@description('AVD agent installation settings. A modulesUrl override is a privileged supply-chain trust decision.')
type avdAgentConfig = {
  @description('Microsoft AVD agent DSC package URL. Defaults to the pinned Configuration_1.0.03419.1309.zip artifact.')
  modulesUrl: string?

  @description('Download the current agent from the host pool endpoint. Defaults to true; the package falls back to its bundled agent on failed discovery/download.')
  useAgentDownloadEndpoint: bool?
}

@export()
@description('One independently managed VM batch. Deployment requests at least one host; no enable switch.')
type sessionHostConfig = {
  @minValue(1)
  @maxValue(100)
  @description('Number of session host VMs in this batch.')
  count: int

  @minValue(0)
  @maxValue(999)
  @description('First index in <prefix>-NN names. Defaults to 0. Reserve nonoverlapping ranges across stacks; retries retain the range.')
  vmStartIndex: int?

  @description('VM size, e.g. Standard_D4as_v5.')
  vmSize: string

  @minLength(1)
  @maxLength(12)
  @description('VM/computer prefix. The complete name including hyphen and padded index must fit 15 characters.')
  namePrefix: string

  @minLength(1)
  @description('Local administrator username.')
  localAdminUsername: string

  @description('Marketplace reference or explicit approved gallery version ID. Gallery latest is not supported.')
  image: imageReferenceConfig

  @description('OS disk storage account type.')
  osDiskType: osDiskStorageType

  @description('OS disk size in GB. Defaults to 128.')
  osDiskSizeGb: int?

  @description('Advanced controller override. Omit for Azure-native SCSI/NVMe selection.')
  diskControllerType: ('SCSI' | 'NVMe')?

  @description('Availability zones. Empty for no zone; selection uses the absolute host index.')
  availabilityZones: int[]?

  @description('Enable encryption at host; requires the subscription feature.')
  encryptionAtHost: bool

  @description('VM security type. Defaults to TrustedLaunch.')
  securityType: vmSecurityType?

  @description('Enroll Entra ID-joined hosts in Intune; requires licensing and MDM scope.')
  intuneEnrollment: bool

  @description('Optional endpoint-first AVD agent settings.')
  agent: avdAgentConfig?

  @description('Required for domain-joined identity providers.')
  domain: domainJoinConfig?
}
