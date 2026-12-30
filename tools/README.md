# Optional operator tools

Run these standalone utilities from the repository root in PowerShell 7 or later.
Neither deployment nor CI calls them.

| Task | Script |
| --- | --- |
| [Set the published desktop label](#set-the-desktop-label) | [Set-AvdDesktopFriendlyName.ps1](Set-AvdDesktopFriendlyName.ps1) |
| [Review a saved ARM preview](#what-if-report) | [ConvertTo-WhatIfReport.ps1](ConvertTo-WhatIfReport.ps1) |

## Set the desktop label

After the Desktop application group publishes its desktop, use this utility to set
the label users see in their feed. Bicep does not manage the desktop's
`properties.friendlyName`. The application group has a separate display name.

### Select the target

- Sign in with Azure CLI (`az`) to the intended tenant and select the target
  subscription. The script checks the active subscription and stops on a mismatch.
  It needs no Az modules or CLI extensions.
- Preview requires `Microsoft.DesktopVirtualization/applicationGroups/desktops/read`.
  Applying the change also requires `Microsoft.DesktopVirtualization/applicationGroups/desktops/write`.
  One option is [Desktop Virtualization Application Group Contributor](https://learn.microsoft.com/azure/virtual-desktop/rbac#desktop-virtualization-application-group-contributor)
  on the target group. Verify [effective denies](../docs/core-redeployment.md#ownership-and-stack-safety)
  permit the write.
- Use the effective AVD metadata resource group, which can differ from AVD Control.
  List desktops and select the final resource name segment, such as `SessionDesktop`.

```powershell
az rest --method get `
  --url '/subscriptions/<subscription-id>/resourceGroups/<metadata-rg>/providers/Microsoft.DesktopVirtualization/applicationGroups/<desktop-app-group>/desktops?api-version=2025-10-10' `
  --query 'value[].{Name:name,FriendlyName:properties.friendlyName}' --output table
```

### Preview and apply

Replace the example values. Preview reads the live desktop and shows its current
label and any proposed change.

```powershell
$desktop = @{
    SubscriptionId       = '<subscription-id>'
    ResourceGroupName    = '<metadata-rg>'
    ApplicationGroupName = '<desktop-app-group>'
    DesktopName          = 'SessionDesktop'
    FriendlyName         = '<published-desktop-display-name>'
}
.\tools\Set-AvdDesktopFriendlyName.ps1 @desktop -WhatIf
```

After reviewing the target and label, request confirmation explicitly.

```powershell
.\tools\Set-AvdDesktopFriendlyName.ps1 @desktop -Confirm
```

An exact match, including case, skips the write. Otherwise the script
[patches](https://learn.microsoft.com/rest/api/desktopvirtualization/desktops/update?view=rest-desktopvirtualization-2025-10-10)
only the label and reads it back. The resource name, ID, workspace and access remain
unchanged. On a request or verification failure, recheck the current value before
retrying. Refresh the client feed if cached. Reapply after desktop recreation.

## What-if report

The renderer runs offline without Azure access or modules. Supply the JSON object
from Azure CLI ARM what-if with `--no-pretty-print`. Azure PowerShell objects and
Deployment Stack output are unsupported. To capture a new preview, use an authorized
CLI session and the same inputs as [Core preview](../infra/README.md#quick-deploy).

```powershell
az deployment sub what-if --subscription '<subscription-id>' --location swedencentral `
  --name avd-pdt-dev-swe --parameters '.\infra\env\dev-productivity.local.bicepparam' `
  --no-pretty-print --output json > whatif.json
if ($LASTEXITCODE -ne 0) { throw 'What-if failed' }

.\tools\ConvertTo-WhatIfReport.ps1 -WhatIfJsonPath .\whatif.json -Title 'AVD - dev'
```

By default the renderer writes `whatif-report.html` beside the input and prints a
Markdown summary. Use `-HtmlOutputPath` to change the destination and
`-MarkdownOutputPath` to append the summary to a file instead.

### Interpret the result

- A failed response or invalid JSON stops rendering. The `changes` array is required.
  Each entry needs nonblank `changeType` and `resourceId` strings. Check the original
  response on error. An older report can still exist.
- Both reports count but omit `NoChange` and `Ignore` from the resource list.
  An empty array or only `NoChange` yields **No changes reported**. Any `Ignore`
  triggers **Preview may be incomplete** and, if nothing else is listed,
  **No actionable changes listed**.
- `Ignore` can mean a resource falls outside the template or ARM reached
  [expansion limits](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-what-if#limitations).
  Inspect raw `diagnostics` even without a warning. The report omits them.
- **ARM what-if cannot preview stack-unmanage deletions or detachments.** Complete
  the [ownership check](../docs/core-redeployment.md#check-existing-core-ownership)
  before updating a stack. A clean prediction cannot establish deployment success.

### Protect the files

The raw JSON is unredacted. Report redaction uses secret-like property names and
case-sensitive literals supplied through `-SensitiveValue` in delta values. It can miss
sensitive data and leaves names and IDs visible. Keep secrets out of command history.
Restrict file access, review before sharing, keep inputs and outputs out of Git and
delete them when no longer needed.
