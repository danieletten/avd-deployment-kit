# Customize an AVD image

Start with a private copy of [Productivity](env/dev-productivity.bicepparam) or
[Engineering](env/dev-engineering.bicepparam). Edit the single `imageBuilds` entry.
The fragments below replace or extend the indicated fields. Keep the profile's
identity, template prefix, distribution, staging and build settings.

For deployment and permissions, see [Deploy Image Builder](README.md).
For the full property contract, see [imageBuilds](REFERENCE.md#imagebuilds)
and the [builder module](modules/image-builder.bicep).

## Select a source

| `imagePreset` | Marketplace offer | SKU with the default `windowsVersion: '26h2'` |
| --- | --- | --- |
| `MultiSession` (default) | `windows-11` | `win11-26h2-avd` |
| `MultiSessionM365` | `office-365` | `win11-26h2-avd-m365` |
| `Personal` | `windows-11` | `win11-26h2-ent` |

The preset publisher is `microsoftwindowsdesktop`. The builder accepts Marketplace
sources only. `baseImage` overrides `publisher`, `offer`, `sku` and `version` individually.
Missing publisher, offer and SKU fields inherit the preset and Windows release.
The source version defaults to `latest`. To pin it, supply an available version.

```bicep
imagePreset: 'MultiSessionM365'
baseImage: { version: '<exact-marketplace-version>' }
```

`imageVersion` names the **output** version. Leave it unset for automatic numbering.
Review [trigger constraints](../docs/image-lifecycle.md#replace-a-template) before pinning either version.

For a new profile, add a matching definition to [non-production](env/gallery-nonprod.bicepparam)
and [production](env/gallery-prod.bicepparam). Use distinct publisher/offer/SKU
combinations within each gallery. Give the profile its own `identityName`,
`templateName`, `imageDefinitionName` and deployment name. Check
[compatibility](../docs/image-lifecycle.md#image-compatibility) before changing a source.

## Choose one customization mode

| Mode | Profile settings | Execution |
| --- | --- | --- |
| Convenience | Omit `customizeSteps`. Select `avdBuiltInScripts` and set `installWindowsUpdates` as needed. | Selected scripts in fixed order, then Windows Update by default. |
| Native (both tracked profiles) | Supply the entire `customizeSteps` array. | Array order only. Specify every script, restart and update explicitly. |

The deployment guard rejects `customizeSteps` together with either convenience
setting, even `avdBuiltInScripts: {}` or `installWindowsUpdates: false`. An empty
`customizeSteps` array still selects native mode. Both modes support
[post-customization validators](#validate-image-content).

## Native profiles

### Productivity with Microsoft 365 Apps

Use [dev-productivity.bicepparam](env/dev-productivity.bicepparam) for the complete sequence.
`MultiSessionM365` supplies Office. Check shared computer activation and licensing
for the intended users during [AVD acceptance](../docs/image-lifecycle.md#perform-avd-acceptance).

1. `Download-TimezoneRedirection` downloads the script to Windows Temp using
   a commit-specific URI and SHA-256. `Configure-Productivity` runs and removes the file.
2. `Restart-Productivity` precedes `Patch-Productivity`. Keep the [FSLogix steps](#fslogix-and-restarts)
   after patching.
3. `Validate-Microsoft365` requires `WINWORD.EXE` and a readable product version.
   Add a version assertion if the application baseline requires one.

### Engineering

Use [dev-engineering.bicepparam](env/dev-engineering.bicepparam).
The `MultiSession` source uses the following order.

1. `Enable-WSL` enables `Microsoft-Windows-Subsystem-Linux` with `-NoRestart`.
   `Restart-Engineering` completes the change before further customization.
2. `Configure-TimezoneRedirection` runs the pinned script directly with
   `scriptUri` and `sha256Checksum`. `Patch-Engineering` precedes FSLogix.
3. `Validate-WSL` checks the optional feature state is `Enabled`. Provision and
   test any required distribution, tooling or virtualization support separately.

### FSLogix and restarts

Both profiles run `ensureLatestStableFslogix` after Windows Update. It downloads
the current stable archive from `https://aka.ms/fslogix-latest`, checks the x64
installer's Microsoft signature and records its file version in
`C:\AVDImage\FSLogixExpectedVersion.txt`. A fixed OS source still permits FSLogix
and Windows updates to change between runs.

- The installer runs only for a missing or older installation. A newer installed
  version stops the build for review. Setup accepts exit codes 0 and 3010.
- Keep `ensureLatestStableFslogix-windowsRestart` after setup, including when setup
  was skipped. Leave the version file available through validation.
- `Validate-FSLogix` compares the four-part version with
  [`InstallVersion`](https://learn.microsoft.com/en-us/troubleshoot/sharepoint/sync/fslogix-unsupported-environment-sync-error-vm#check-the-version-of-fslogix-on-one-virtual-machine).
  It checks the executable, service path, automatic startup and LocalSystem account.
  Verify the running service on the deployed host.

Keep share paths and user data out of the generalized image. Compute applies
[workload-specific FSLogix settings](../docs/fslogix.md#session-host-bootstrap).
Leave generalization to Image Builder. Complete any installer-required restart
before validating or capturing the image.

### Add an approved custom script

Insert a step in `customizeSteps` at the point required by its dependencies.
Use a reviewed immutable URI reachable during the build. Compute the checksum
from the independently reviewed local file.

```powershell
(Get-FileHash -LiteralPath '<reviewed-local-script-path>' -Algorithm SHA256).Hash.ToLowerInvariant()
```

Replace both placeholders. Use elevation and SYSTEM only when the installer needs them.

```bicep
{
  type: 'PowerShell'
  name: 'Install-ApprovedApplication'
  runElevated: true
  runAsSystem: true
  scriptUri: '<approved-immutable-script-uri>'
  sha256Checksum: '<lowercase-sha256-of-reviewed-script>'
}
```

Use either `scriptUri` or `inline` for PowerShell. For arguments, follow the
Productivity `File` then `PowerShell` pattern. Set `sourceUri`, `destination` and
`sha256Checksum` on the download and execute the local file in the next step.
Validate native installer exit codes explicitly. Suppress installer-initiated
reboots and insert `WindowsRestart` where required.

Check the [AIB customizer schema](https://learn.microsoft.com/azure/virtual-machines/linux/image-builder-json#properties-customize)
for each step. Bicep accepts free-form customizer objects. The kit provisions
neither private artifact hosting nor a build VM identity for downloads. Keep
credentials, SAS tokens and secrets out of URLs, commands, logs and images.
A wrapper checksum covers only its own bytes. Verify secondary downloads too.

## Convenience mode

### Basic AVD image

For a basic multi-session profile, omit `customizeSteps` and use these fields.

```bicep
imagePreset: 'MultiSession'
avdBuiltInScripts: {
  timezoneRedirection: true
}
installWindowsUpdates: true
```

This runs time-zone redirection followed by Windows Update. When converting a
native profile, adapt `validationSteps` to the source image and preceding steps.
`Validate-Microsoft365` requires Word with a product version. `Validate-WSL`
requires WSL to be enabled after restart. `Validate-FSLogix` requires the
expected-version marker created by `ensureLatestStableFslogix`. Keep the native
sequence where required validation or managed FSLogix prerequisites depend on it.

### Microsoft scripts and order

`builtInScriptsVersion` selects a [dated folder under master](https://github.com/Azure/RDS-Templates/tree/master/CustomImageTemplateScripts/CustomImageTemplateScripts_2024-03-27)
(default `2024-03-27`). Review the selected files and their downstream downloads
before use. The convenience path has no immutable content pin. Some scripts log
errors without failing the step. Check the installed result in a validator.

| Order | Field inside `avdBuiltInScripts` | Script and effect |
| --- | --- | --- |
| 1 | `languagePacks` | `InstallLanguagePacks.ps1` uses Windows servicing. Supply supported display names from the script's ValidateSet. |
| 2 | First language in that list | `SetDefaultLang.ps1` sets UI language, locale, culture, keyboard list and region for the welcome screen and new users. |
| 3 | `timezoneRedirection: true` | `TimezoneRedirection.ps1` sets `fEnableTimeZoneRedirection=1` for client time-zone redirection. |
| 4 | `multimediaRedirection` | `MultiMediaRedirection.ps1` installs the host and configures selected browser policies. |
| 5 | `windowsOptimizations` | `WindowsOptimization.ps1` applies the selected categories. |

Put the desired UI language first. An empty list skips both language steps.

```bicep
avdBuiltInScripts: {
  languagePacks: ['English (United States)', 'Dutch (Netherlands)']
  timezoneRedirection: true
}
```

Use native steps for independent regional settings or a different sequence.
Omitting a setting does not remove existing software or policies.

### Multimedia Redirection

Include all three values to enable MMR. This example targets Edge.

```bicep
avdBuiltInScripts: {
  multimediaRedirection: {
    enableEdge: true
    enableChrome: false
    vcRedistributableLink: 'https://aka.ms/vs/17/release/vc_redist.x64.exe'
  }
}
```

- Even with both flags false, the script installs VC++ and the MMR host from
  `https://aka.ms/avdmmr/msi` and sets MSRDC `ReleaseRing=insider`.
  Omit the entire object to skip MMR.
- A true flag forces the corresponding browser extension policy.
  `enableChrome: true` can install Chrome if `Get-Package` does not detect it.
  Allow the required downloads and extension stores.
- Use reviewed native artifacts if you need to pin the host version or avoid
  these side effects. Test media redirection from the target client.

### Teams prerequisites

The profiles do not install Teams or configure Teams media optimization.
For [Teams on AVD](https://learn.microsoft.com/azure/virtual-desktop/teams-on-avd),
plan the supported Teams installation and [SlimCore client and endpoint requirements](https://learn.microsoft.com/microsoftteams/vdi-2)
separately. Verify optimization in a session. Neither the Office preset nor browser
MMR establishes Teams readiness.

### Windows optimization settings

Omit `windowsOptimizations` or use `[]` to skip optimization. Select only required
categories. For example, to keep OneDrive and avoid legacy IE removal, use a subset.

```bicep
avdBuiltInScripts: {
  windowsOptimizations: ['ScheduledTasks', 'Autologgers', 'DiskCleanup']
}
```

| Categories | Review before enabling |
| --- | --- |
| `All` | Includes Edge policies, `RemoveLegacyIE` and `RemoveOneDrive`. No exclusions. |
| `WindowsMediaPlayer`, `RemoveLegacyIE`, `RemoveOneDrive` | Component or application removal and dependent workloads |
| `ScheduledTasks`, `Autologgers`, `Services` | Disabled tasks, traces and services |
| `DefaultUserSettings`, `NetworkOptimizations` | Default-profile and workstation registry changes |
| `LGPO`, `Edge` | Local policy and browser associations. The LGPO fallback can require an existing `LGPO.exe`. |
| `DiskCleanup` | Removal of temporary files, logs and diagnostics |

Review the mutable [VDOT configuration files](https://github.com/Azure/RDS-Templates/tree/master/VDOT-ConfigurationFiles)
and applicable associations XML. Use native steps for changes to individual actions.

### Windows Update

`installWindowsUpdates` belongs on the profile. It defaults to true and appends
Windows Update after the selected scripts. Set it to false to skip that pass.
Both native profiles explicitly use the same search criteria (`IsInstalled=0`),
exclude titles matching `*Preview*` and limit the pass to 40 updates. Use native
mode to change the order, limit or filters. Check patch compliance separately.

## Validate image content

Add checks to `validationSteps` in execution order. Use `File` to stage a reviewed
validator and `PowerShell` to execute it, or use an inline check. For example,
after selecting time-zone redirection, check the installed policy.

```bicep
{
  type: 'PowerShell'
  name: 'Validate-TimezoneRedirection'
  runElevated: true
  validExitCodes: [0]
  inline: [
    '$ErrorActionPreference = "Stop"'
    '$path = "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows NT\\Terminal Services"'
    'if ((Get-ItemPropertyValue -LiteralPath $path -Name fEnableTimeZoneRedirection) -ne 1) { throw "Time-zone policy missing" }'
  ]
}
```

Use terminating errors. A failed validator blocks distribution. Both tracked
profiles check this policy and FSLogix after their profile-specific check.

### Software inventory

Keep `Collect-ImageInventory` last in `validationSteps`. Both profiles embed the shared
[Windows PowerShell collector](scripts/Collect-ImageInventory.ps1) at parameter
compilation. It emits JSON to the validation log. A new script revision requires
a new template. Required source failures fail validation after emission. Optional
component gaps remain visible in the report.

For the collection scope, log markers and report commands, follow
[build-time inventory](../docs/image-lifecycle.md#build-time-software-inventory).
