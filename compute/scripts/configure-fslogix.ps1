[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$ProfilesShareUncPath,

    [Parameter(Mandatory)]
    [bool]$EnableEntraKerberos
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$service = Get-Service -Name 'frxsvc' -ErrorAction Stop
if ($service.Status -ne 'Running') {
    throw 'FSLogix Apps service (frxsvc) must be installed and running in the session host image before bootstrap.'
}

$settings = @(
    @{ Key = 'SOFTWARE\FSLogix\Profiles'; Name = 'VHDLocations'; Kind = [Microsoft.Win32.RegistryValueKind]::String; Value = $ProfilesShareUncPath }
    @{ Key = 'SOFTWARE\FSLogix\Profiles'; Name = 'VolumeType'; Kind = [Microsoft.Win32.RegistryValueKind]::String; Value = 'vhdx' }
    @{ Key = 'SOFTWARE\FSLogix\Profiles'; Name = 'DeleteLocalProfileWhenVHDShouldApply'; Kind = [Microsoft.Win32.RegistryValueKind]::DWord; Value = 1 }
    @{ Key = 'SOFTWARE\FSLogix\Profiles'; Name = 'FlipFlopProfileDirectoryName'; Kind = [Microsoft.Win32.RegistryValueKind]::DWord; Value = 1 }
)
if ($EnableEntraKerberos) {
    $settings += @(
        @{ Key = 'SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters'; Name = 'CloudKerberosTicketRetrievalEnabled'; Kind = [Microsoft.Win32.RegistryValueKind]::DWord; Value = 1 }
        @{ Key = 'SOFTWARE\Policies\Microsoft\AzureADAccount'; Name = 'LoadCredKeyFromProfile'; Kind = [Microsoft.Win32.RegistryValueKind]::DWord; Value = 1 }
    )
}
$settings += @{ Key = 'SOFTWARE\FSLogix\Profiles'; Name = 'Enabled'; Kind = [Microsoft.Win32.RegistryValueKind]::DWord; Value = 1 }

$registry = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
    [Microsoft.Win32.RegistryHive]::LocalMachine,
    [Microsoft.Win32.RegistryView]::Registry64
)
try {
    foreach ($setting in $settings) {
        $key = $registry.CreateSubKey($setting.Key)
        try {
            if ($setting.Name -notin $key.GetValueNames() -or
                $key.GetValueKind($setting.Name) -ne $setting.Kind -or
                $key.GetValue($setting.Name) -cne $setting.Value) {
                $key.SetValue($setting.Name, $setting.Value, $setting.Kind)
            }

            if ($key.GetValueKind($setting.Name) -ne $setting.Kind -or
                $key.GetValue($setting.Name) -cne $setting.Value) {
                throw "FSLogix bootstrap verification failed: HKLM\$($setting.Key)\$($setting.Name)."
            }
        }
        finally {
            $key.Dispose()
        }
    }
}
finally {
    $registry.Dispose()
}

Write-Output 'FSLogix bootstrap registry settings verified. End-to-end user profile validation is still required.'
