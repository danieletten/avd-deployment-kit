@description('Required. Actual template name returned by the pinned AVM, including its generated suffix.')
param imageTemplateName string

resource imageTemplate 'Microsoft.VirtualMachineImages/imageTemplates@2025-10-01' existing = {
  name: imageTemplateName
}

resource sourceImageTrigger 'Microsoft.VirtualMachineImages/imageTemplates/triggers@2025-10-01' = {
  parent: imageTemplate
  name: 'sourceImage'
  properties: {
    kind: 'SourceImage'
  }
}
