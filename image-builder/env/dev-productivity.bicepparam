using '../main.bicep'

var workload = 'avd'
var env = 'dev'
var region = 'swe'
var instance = '001'
var subscriptionId = '<subscription-id>'
var galleryResourceGroup = '<resource-group-name>'
var galleryName = '<gallery-name>'
var timezoneScriptUri = 'https://raw.githubusercontent.com/Azure/RDS-Templates/75a26db49eb5f3b8d104ef6823bc84fff96972c0/CustomImageTemplateScripts/CustomImageTemplateScripts_2024-03-27/TimezoneRedirection.ps1'
var timezoneScriptSha256 = 'b8dbc50b02f64cc7a99f6eeb7ada676673c9e431255e69f3e7a97a027becd8d5'

param environment = env
param location = 'swedencentral'
param identityProvider = 'EntraID' // Tag metadata only; does not join the build VM.
param resourceGroupImages = 'rg-${workload}-image-build-${env}-${region}-${instance}'
param nonProductionGalleryResourceId = '/subscriptions/${subscriptionId}/resourceGroups/${galleryResourceGroup}/providers/Microsoft.Compute/galleries/${galleryName}'

// Deploy only Productivity with its own deployment name, after the non-production gallery.
// Reuse the existing template for unchanged builds; see docs/image-lifecycle.md.
// Omit the prefix for native IT_* staging; replace it with an ID only for pre-created staging.
// generationId is generated per deployment; pin the same seed only for paired what-if/deploy operations.
param imageBuilds = [
  {
    identityName: 'id-${workload}-image-productivity-${env}-${region}-${instance}'
    templateName: 'it-${workload}-productivity-${env}-${region}-${instance}'
    stagingResourceGroupNamePrefix: 'rg-avd-aib-staging-productivity'
    // stagingResourceGroupResourceId: '/subscriptions/<subscription-id>/resourceGroups/rg-avd-aib-staging-productivity-r001'
    // distributionRoleName defaults to 'AVD Image Builder Distribution (<identityName>)'.
    imageDefinitionName: 'avd-productivity'
    imagePreset: 'MultiSessionM365'
    windowsVersion: '26h2'
    // provenance: {
    //   workload: workload
    //   sourceRevision: '<reviewed-source-revision>' // Optional; never inferred from Git.
    // }
    // baseImage: { version: 'latest' } // Omitted fields inherit the selected preset.
    // imageVersion: '1.0.0' // Omit for AIB-generated versions and SourceImage triggers.
    autoBuild: false
    rebuildOnNewSourceImage: false
    optimizeVmBoot: false
    lockKind: 'CanNotDelete'
    buildVmSize: 'Standard_D4s_v5'
    buildOsDiskSizeGb: 128
    buildTimeoutInMinutes: 0 // AIB default: 240 minutes.
    excludeFromLatest: true
    storageAccountType: 'Standard_ZRS'
    // The builder region is always included, even if removed from this list.
    replicationRegions: ['swedencentral', 'northeurope']
    // Omit buildNetwork for AIB-managed networking; existing-network permissions are prerequisites.
    // buildNetwork: {
    //   subnetResourceId: '<existing-build-subnet-resource-id>'
    //   proxyVmSize: '' // Default Standard_A1_v2; omit when using the ACI subnet below.
    //   // containerInstanceSubnetResourceId: '<existing-ACI-subnet-resource-id>' // Replaces proxyVmSize.
    // }
    // Convenience mode only: remove customizeSteps before using these options.
    // See image-builder/CUSTOMIZATIONS.md for convenience-mode
    // examples and script side effects.
    // builtInScriptsVersion: '2024-03-27'
    // avdBuiltInScripts: {
    //   languagePacks: []
    //   timezoneRedirection: false
    //   // Omit multimediaRedirection to skip MMR; object presence opts in.
    //   // multimediaRedirection: {
    //   //   enableEdge: true
    //   //   enableChrome: false // true can also install Chrome.
    //   //   vcRedistributableLink: 'https://aka.ms/vs/17/release/vc_redist.x64.exe'
    //   // }
    //   windowsOptimizations: [] // Or explicit categories; All also removes legacy IE/OneDrive.
    // }
    // installWindowsUpdates: true // Presence is forbidden alongside customizeSteps, even if false.
    customizeSteps: [
      {
        type: 'File'
        name: 'Download-TimezoneRedirection'
        sourceUri: timezoneScriptUri
        sha256Checksum: timezoneScriptSha256
        destination: 'C:\\Windows\\Temp\\TimezoneRedirection.ps1'
      }
      {
        type: 'PowerShell'
        name: 'Configure-Productivity'
        runElevated: true
        runAsSystem: true
        inline: [
          '$ErrorActionPreference = "Stop"'
          '& C:\\Windows\\Temp\\TimezoneRedirection.ps1'
          'Remove-Item C:\\Windows\\Temp\\TimezoneRedirection.ps1'
        ]
      }
      {
        type: 'WindowsRestart'
        name: 'Restart-Productivity'
        restartTimeout: '10m'
      }
      {
        type: 'WindowsUpdate'
        name: 'Patch-Productivity'
        searchCriteria: 'IsInstalled=0'
        filters: ['exclude:$_.Title -like \'*Preview*\'', 'include:$true']
        updateLimit: 40
      }
      {
        name: 'ensureLatestStableFslogix'
        type: 'PowerShell'
        runAsSystem: true
        runElevated: true
        inline: [
          '$ErrorActionPreference = "Stop"'
          '$ProgressPreference = "SilentlyContinue"'
          '$workPath = "C:\\AVDImage\\FSLogix"'
          '$archivePath = "$workPath\\FSLogix.zip"'
          '$installedExecutable = "C:\\Program Files\\FSLogix\\Apps\\frxsvc.exe"'
          'New-Item -Path $workPath -ItemType Directory -Force | Out-Null'
          'Invoke-WebRequest -Uri "https://aka.ms/fslogix-latest" -OutFile $archivePath -UseBasicParsing'
          'Expand-Archive -Path $archivePath -DestinationPath $workPath -Force'
          '$setup = Get-ChildItem -Path $workPath -Filter "FSLogixAppsSetup.exe" -File -Recurse | Where-Object { $_.FullName -like "*\\x64\\*" } | Select-Object -First 1'
          'if (-not $setup) { throw "The latest stable FSLogix package does not contain the x64 installer." }'
          '$signature = Get-AuthenticodeSignature -LiteralPath $setup.FullName'
          'if ($signature.Status -ne "Valid" -or $signature.SignerCertificate.Subject -notmatch "Microsoft Corporation") { throw "The FSLogix installer does not have a valid Microsoft signature." }'
          '$expectedVersionText = ($setup.VersionInfo.FileVersion -replace "[^0-9.].*$", "")'
          'if ([string]::IsNullOrWhiteSpace($expectedVersionText)) { throw "The FSLogix installer does not expose a usable file version." }'
          '$expectedVersion = [version]$expectedVersionText'
          'Set-Content -LiteralPath "C:\\AVDImage\\FSLogixExpectedVersion.txt" -Value $expectedVersionText -Encoding ASCII'
          '$installedVersion = $null'
          'if (Test-Path -LiteralPath $installedExecutable -PathType Leaf) {'
          '  $installedVersion = [version]((Get-Item -LiteralPath $installedExecutable).VersionInfo.FileVersion -replace "[^0-9.].*$", "")'
          '}'
          'if ($installedVersion -eq $expectedVersion) {'
          '  Write-Output "Latest stable FSLogix version $expectedVersion is already installed."'
          '} elseif ($installedVersion -and $installedVersion -gt $expectedVersion) {'
          '  throw "Installed FSLogix version $installedVersion is newer than the latest stable package $expectedVersion; review the source image and official stable package."'
          '} else {'
          '  Write-Output "Installing or upgrading FSLogix: $installedVersion -> $expectedVersion"'
          '  $process = Start-Process -FilePath $setup.FullName -ArgumentList "/install /quiet /norestart" -Wait -PassThru'
          '  if ($process.ExitCode -notin @(0, 3010)) { throw "FSLogix setup failed with exit code $($process.ExitCode)." }'
          '  Write-Output "FSLogix setup completed with version $expectedVersion."'
          '}'
          'Remove-Item -Path $workPath -Recurse -Force -ErrorAction SilentlyContinue'
        ]
      }
      {
        name: 'ensureLatestStableFslogix-windowsRestart'
        type: 'WindowsRestart'
      }
    ]
    validationSteps: [
      {
        type: 'PowerShell'
        name: 'Validate-Microsoft365'
        runElevated: true
        validExitCodes: [0]
        inline: [
          '$ErrorActionPreference = "Stop"'
          '$wordPath = "C:\\Program Files\\Microsoft Office\\root\\Office16\\WINWORD.EXE"'
          'if (!(Test-Path -LiteralPath $wordPath -PathType Leaf)) { throw "Microsoft 365 Word is missing at $wordPath. Verify the MultiSessionM365 source image." }'
          '$wordVersion = (Get-Item -LiteralPath $wordPath).VersionInfo.ProductVersion'
          'if ([string]::IsNullOrWhiteSpace($wordVersion)) { throw "Word product version is missing. Review the Microsoft 365 installation in the source image." }'
          'Write-Output "Validated Microsoft 365 Word product version: $wordVersion"'
        ]
      }
      {
        type: 'PowerShell'
        name: 'Validate-TimezoneRedirection'
        runElevated: true
        validExitCodes: [0]
        inline: [
          '$ErrorActionPreference = "Stop"'
          '$policyPath = "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows NT\\Terminal Services"'
          '$timezoneEnabled = Get-ItemPropertyValue -LiteralPath $policyPath -Name fEnableTimeZoneRedirection -ErrorAction Stop'
          'if ($timezoneEnabled -ne 1) { throw "Expected fEnableTimeZoneRedirection=1 at $policyPath; found $timezoneEnabled. Review Configure-Productivity and the pinned time-zone script." }'
        ]
      }
      {
        type: 'PowerShell'
        name: 'Validate-FSLogix'
        runElevated: true
        validExitCodes: [0]
        inline: [
          '$ErrorActionPreference = "Stop"'
          '$markerPath = "C:\\AVDImage\\FSLogixExpectedVersion.txt"'
          'if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf)) { throw "FSLogix expected-version marker is missing at $markerPath." }'
          '$expectedVersionText = ([string](Get-Content -LiteralPath $markerPath -Raw)).Trim()'
          '$versionPattern = "^[0-9]+(\\.[0-9]+){3}\\z"'
          '$expectedVersion = $null'
          'if ($expectedVersionText -notmatch $versionPattern -or -not [version]::TryParse($expectedVersionText, [ref]$expectedVersion)) { throw "Invalid FSLogix expected version in $markerPath." }'
          'Write-Output "Expected FSLogix version: $expectedVersion"'
          '$appsKey = "HKLM:\\SOFTWARE\\FSLogix\\Apps"'
          '$observedVersionText = Get-ItemPropertyValue -LiteralPath $appsKey -Name InstallVersion'
          'Write-Output "Observed FSLogix InstallVersion: $observedVersionText"'
          '$observedVersion = $null'
          'if ($observedVersionText -isnot [string] -or $observedVersionText -notmatch $versionPattern -or -not [version]::TryParse($observedVersionText, [ref]$observedVersion)) { throw "Invalid FSLogix InstallVersion at $appsKey." }'
          'if ($observedVersion -ne $expectedVersion) { throw "FSLogix version mismatch: expected $expectedVersion, observed $observedVersion." }'
          '$servicePath = "C:\\Program Files\\FSLogix\\Apps\\frxsvc.exe"'
          'if (-not (Test-Path -LiteralPath $servicePath -PathType Leaf)) { throw "FSLogix service executable is missing at $servicePath." }'
          '$service = Get-CimInstance -ClassName Win32_Service -Filter "Name = \'frxsvc\'"'
          'if (-not $service) { throw "FSLogix Apps service (frxsvc) is not registered." }'
          'if ($service.StartMode -ne "Auto" -or $service.StartName -ne "LocalSystem") { throw "FSLogix Apps service must start automatically as LocalSystem; found $($service.StartMode) and $($service.StartName)." }'
          'if ($service.PathName -notin @($servicePath, (\'"{0}"\' -f $servicePath))) { throw "FSLogix Apps service must point to $servicePath; found $($service.PathName)." }'
        ]
      }
      {
        type: 'PowerShell'
        name: 'Collect-ImageInventory'
        runElevated: true
        validExitCodes: [0]
        inline: split(replace(loadTextContent('../scripts/Collect-ImageInventory.ps1'), '\r\n', '\n'), '\n')
      }
    ]
  }
]

param tags = {
  owner: 'platform-team'
  costCenter: 'it'
  managedBy: 'bicep'
  deploymentSource: 'bicep'
}
