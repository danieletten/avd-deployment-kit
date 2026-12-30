$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Get-MetadataText($Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    ([string]$Value).Trim()
}

function Open-MachineRegistryKey($Path, $View = 'Registry64') {
    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', $View)
    try {
        $baseKey.OpenSubKey($Path)
    } finally {
        $baseKey.Dispose()
    }
}

function Get-RegistryValues($Path, [string[]]$Names) {
    $key = Open-MachineRegistryKey $Path
    if ($null -eq $key) { return }
    try {
        $values = @{}
        foreach ($name in $Names) {
            $values[$name] = $key.GetValue($name, $null, 'DoNotExpandEnvironmentNames')
        }
        $values
    } finally {
        $key.Dispose()
    }
}

function Get-InstalledSoftware($View) {
    $root = Open-MachineRegistryKey 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' $View
    if ($null -eq $root) { throw 'Machine uninstall registry root is missing.' }
    try {
        [string[]]$entryIds = $root.GetSubKeyNames()
        [Array]::Sort($entryIds, [StringComparer]::Ordinal)
        foreach ($entryId in $entryIds) {
            $entry = $root.OpenSubKey($entryId)
            if ($null -eq $entry) { throw 'An enumerated uninstall entry disappeared during collection.' }
            try {
                $displayName = Get-MetadataText ($entry.GetValue('DisplayName', $null, 'DoNotExpandEnvironmentNames'))
                if ($null -ne $displayName) {
                    [ordered]@{
                        displayName = $displayName
                        displayVersion = Get-MetadataText ($entry.GetValue('DisplayVersion', $null, 'DoNotExpandEnvironmentNames'))
                        publisher = Get-MetadataText ($entry.GetValue('Publisher', $null, 'DoNotExpandEnvironmentNames'))
                        registryView = $View
                        registryEntryId = $entryId
                    }
                }
            } finally {
                $entry.Dispose()
            }
        }
    } finally {
        $root.Dispose()
    }
}

function Get-ExecutableVersion([string[]]$RelativePaths) {
    $programDirectories = @(
        [Environment]::GetFolderPath('ProgramFiles')
        [Environment]::GetFolderPath('ProgramFilesX86')
    )
    foreach ($relativePath in $RelativePaths) {
        foreach ($directory in $programDirectories) {
            if (-not $directory) { continue }
            $path = Join-Path $directory $relativePath
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                return [ordered]@{ version = Get-MetadataText (Get-Item -LiteralPath $path).VersionInfo.ProductVersion }
            }
        }
    }
}

function Invoke-InventorySource($Name, [scriptblock]$Collect, [switch]$Optional) {
    try {
        $items = @(& $Collect)
    } catch {
        $collectionStatus[$Name] = 'failed'
        $limitations.Add("Could not collect ${Name}; data from this source is unavailable.")
        if ($Optional) { return $null }
        $requiredFailures.Add($Name)
        return
    }

    $collectionStatus[$Name] = 'collected'
    if ($Optional) {
        if ($items.Count -eq 0) {
            $collectionStatus[$Name] = 'notInstalled'
            return $null
        } else {
            foreach ($value in $items[0].Values) {
                if (-not $value) {
                    $collectionStatus[$Name] = 'metadataUnavailable'
                    $limitations.Add("Some ${Name} metadata was unavailable.")
                    break
                }
            }
        }
    }
    $items
}

$collectionStatus = [ordered]@{}
$requiredFailures = [System.Collections.Generic.List[string]]::new()
$limitations = [System.Collections.Generic.List[string]]::new()
$limitations.Add('Null fields indicate unavailable metadata. notInstalled means no evidence in the checked machine-wide locations.')
$limitations.Add('The software list includes only named machine-wide uninstall entries. Provisioned packages do not describe per-user installations.')
$limitations.Add('Hotfixes include only CBS updates exposed by Win32_QuickFixEngineering; they are not a complete update history or patch compliance result.')

$operatingSystem = Invoke-InventorySource operatingSystem {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property Caption, BuildNumber, OSArchitecture
    $release = Get-RegistryValues 'SOFTWARE\Microsoft\Windows NT\CurrentVersion' @('EditionID', 'DisplayVersion', 'UBR')
    if (-not $os -or -not $os.BuildNumber -or $null -eq $release) {
        throw 'Required Windows operating system sources are unavailable.'
    }
    [ordered]@{
        # CIM Caption avoids the legacy Windows 10 ProductName on some Windows 11 builds.
        productName = Get-MetadataText $os.Caption
        edition = Get-MetadataText $release.EditionID
        displayVersion = Get-MetadataText $release.DisplayVersion
        buildNumber = Get-MetadataText $os.BuildNumber
        ubr = $release.UBR
        architecture = Get-MetadataText $os.OSArchitecture
    }
}

$components = [ordered]@{
    fsLogix = Invoke-InventorySource fsLogix -Optional {
        $fsLogix = Get-RegistryValues 'SOFTWARE\FSLogix\Apps' @('InstallVersion')
        if ($null -ne $fsLogix) {
            [ordered]@{ version = Get-MetadataText $fsLogix.InstallVersion }
        }
    }
    microsoft365Apps = Invoke-InventorySource microsoft365Apps -Optional {
        $clickToRun = 'SOFTWARE\Microsoft\Office\ClickToRun'
        $office = Get-RegistryValues "$clickToRun\Inventory\Office\16.0" @('OfficePackageVersion', 'OfficeProductReleaseIds')
        $configuration = Get-RegistryValues "$clickToRun\Configuration" @('Platform')
        if ($null -ne $office -or $null -ne $configuration) {
            [string[]]$productIds = @(($office.OfficeProductReleaseIds -split ',') | ForEach-Object { Get-MetadataText $_ } | Where-Object { $_ })
            [Array]::Sort($productIds, [StringComparer]::Ordinal)
            [ordered]@{
                version = Get-MetadataText $office.OfficePackageVersion
                architecture = Get-MetadataText $configuration.Platform
                productIds = $productIds
            }
        }
    }
    microsoftEdge = Invoke-InventorySource microsoftEdge -Optional { Get-ExecutableVersion 'Microsoft\Edge\Application\msedge.exe' }
    googleChrome = Invoke-InventorySource googleChrome -Optional { Get-ExecutableVersion 'Google\Chrome\Application\chrome.exe' }
    powerShell7 = Invoke-InventorySource powerShell7 -Optional { Get-ExecutableVersion @('PowerShell\7\pwsh.exe', 'PowerShell\7-preview\pwsh.exe') }
}

$installedSoftware = @(
    Invoke-InventorySource installedSoftware64 { Get-InstalledSoftware Registry64 }
    Invoke-InventorySource installedSoftware32 { Get-InstalledSoftware Registry32 }
)
$provisionedPackages = @(Invoke-InventorySource provisionedPackages {
    Get-AppxProvisionedPackage -Online | ForEach-Object {
        [pscustomobject][ordered]@{
            name = Get-MetadataText $_.DisplayName
            version = Get-MetadataText $_.Version
            architecture = Get-MetadataText $_.Architecture
            packageName = Get-MetadataText $_.PackageName
        }
    } | Sort-Object -Property packageName, name, version, architecture -Culture en-US -CaseSensitive
})
$hotfixes = @(Invoke-InventorySource hotfixes {
    Get-CimInstance -ClassName Win32_QuickFixEngineering -Property HotFixID, Description | ForEach-Object {
        [pscustomobject][ordered]@{
            hotfixId = Get-MetadataText $_.HotFixID
            description = Get-MetadataText $_.Description
        }
    } | Sort-Object -Property hotfixId, description -Culture en-US -CaseSensitive
})

$inventory = [ordered]@{
    schemaVersion = 1
    collectedAtUtc = [DateTime]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    operatingSystem = if ($null -eq $operatingSystem) { $null } else { $operatingSystem }
    components = $components
    installedSoftware = $installedSoftware
    provisionedPackages = $provisionedPackages
    hotfixes = $hotfixes
    collectionStatus = $collectionStatus
    limitations = $limitations.ToArray()
}
$json = ConvertTo-Json -InputObject $inventory -Depth 8
if ([string]::IsNullOrWhiteSpace($json)) { throw 'Image inventory serialization produced no JSON.' }
Write-Output 'AVD_IMAGE_INVENTORY_JSON_BEGIN'
Write-Output $json
Write-Output 'AVD_IMAGE_INVENTORY_JSON_END'

if ($requiredFailures.Count -gt 0) {
    throw "Required image inventory sources failed: $($requiredFailures -join ', ')."
}
