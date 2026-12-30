#requires -Version 7.0

<#
.SYNOPSIS
    Manually updates the friendly name of an existing published AVD desktop.
.DESCRIPTION
    Requires an authenticated Azure CLI session with the specified subscription active.
    Changes only the desktop friendly name, then reads it back for verification.
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('\S')]
    [string]$SubscriptionId,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('\S')]
    [string]$ResourceGroupName,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('\S')]
    [string]$ApplicationGroupName,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('\S')]
    [string]$DesktopName,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('\S')]
    [string]$FriendlyName
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI is required. Install it separately before running this script.'
}

$accountJson = az account show --output json --only-show-errors
if ($LASTEXITCODE -ne 0) {
    throw 'An authenticated Azure CLI session is required. Sign in separately with az login before running this script.'
}
$account = ($accountJson -join "`n") | ConvertFrom-Json
if (-not $account.id -or -not $account.tenantId -or -not $account.user) {
    throw 'An authenticated Azure CLI session is required. Sign in separately with az login before running this script.'
}
if ($account.id -ne $SubscriptionId) {
    throw "The active Azure CLI subscription must match '$SubscriptionId'. Select it separately with az account set --subscription before running this script."
}

$target = "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.DesktopVirtualization/applicationGroups/$ApplicationGroupName/desktops/$DesktopName"
$desktopPath = ($target.Split('/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
$desktopUrl = "${desktopPath}?api-version=2025-10-10"

$desktopJson = az rest --method get --url $desktopUrl --output json --only-show-errors
if ($LASTEXITCODE -ne 0) {
    throw "Failed to read desktop '$target'."
}
$desktop = ($desktopJson -join "`n") | ConvertFrom-Json
if (-not $desktop -or -not $desktop.properties) {
    throw "No desktop properties returned for '$target'."
}
Write-Output "Desktop: $target"
Write-Output "Current friendly name: '$($desktop.properties.friendlyName)'"

if ($desktop.properties.friendlyName -ceq $FriendlyName) {
    Write-Output 'The desired friendly name is already present; no update needed.'
    return
}

if ($PSCmdlet.ShouldProcess($target, "Set desktop friendly name to '$FriendlyName'")) {
    $bodyPath = [System.IO.Path]::GetTempFileName()
    try {
        # A UTF-8 file avoids native-command JSON quoting issues, including on Windows.
        $body = @{ properties = @{ friendlyName = $FriendlyName } } | ConvertTo-Json -Depth 3 -Compress
        [System.IO.File]::WriteAllText($bodyPath, $body, [System.Text.UTF8Encoding]::new($false))
        az rest --method patch --url $desktopUrl --headers 'Content-Type=application/json' --body "@$bodyPath" --output none --only-show-errors
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to update desktop '$target'."
        }
    }
    finally {
        [System.IO.File]::Delete($bodyPath)
    }

    $updatedDesktopJson = az rest --method get --url $desktopUrl --output json --only-show-errors
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to read back desktop '$target' after update."
    }
    $updatedDesktop = ($updatedDesktopJson -join "`n") | ConvertFrom-Json
    if (-not $updatedDesktop -or $updatedDesktop.properties.friendlyName -cne $FriendlyName) {
        throw "Friendly-name verification failed for '$target'. Expected '$FriendlyName'; received '$($updatedDesktop.properties.friendlyName)'."
    }
    Write-Output "Verified friendly name: '$($updatedDesktop.properties.friendlyName)'"
}
