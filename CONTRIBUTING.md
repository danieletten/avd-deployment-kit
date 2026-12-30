# Contributing to the AVD Deployment Kit

Start with a small, reproducible operator problem. For a larger design change, open a feature request first. Use the [security policy](SECURITY.md) for suspected vulnerabilities.

1. Branch from the latest `main`. Keep each pull request focused on one change.
2. Use placeholders in examples. Keep local parameters, generated reports and deployment logs out of Git. Check the staged diff for private data.
3. For Bicep changes, run the [local compilation checks](#local-compilation-checks) across all included entrypoints and tracked parameter files. Update the affected guides, examples and generated references.
4. Describe resource ownership, permissions and lifecycle impact. In particular, flag any resource that a stack could delete on unmanage.
5. State which checks passed, failed or were skipped. A live deployment is optional. Only use an authorized test subscription. Never run teardown against shared resources.

For documentation changes, verify the links and commands against the current source. Keep all examples safe to share.

## Local compilation checks

Use the [Core tool versions](infra/README.md#prerequisites) and run these checks from the repository root.
App Attach is under development and not included in this release, so its check is skipped
when `app-attach/` is absent.

```powershell
az bicep build --file .\infra\main.bicep --stdout > $null
if ($LASTEXITCODE -ne 0) { throw 'Core compilation failed' }
az bicep build --file .\compute\main.bicep --stdout > $null
if ($LASTEXITCODE -ne 0) { throw 'Compute compilation failed' }
az bicep build --file .\image-builder\main.bicep --stdout > $null
if ($LASTEXITCODE -ne 0) { throw 'Image Builder compilation failed' }
az bicep build --file .\image-builder\gallery.bicep --stdout > $null
if ($LASTEXITCODE -ne 0) { throw 'Gallery compilation failed' }
if (Test-Path .\app-attach\main.bicep) {
    az bicep build --file .\app-attach\main.bicep --stdout > $null
    if ($LASTEXITCODE -ne 0) { throw 'App Attach compilation failed' }
}
git ls-files -- 'infra/env/*.bicepparam' 'compute/env/*.bicepparam' 'app-attach/env/*.bicepparam' 'image-builder/env/*.bicepparam' | ForEach-Object {
    az bicep build-params --file ($_.Replace('/', '\')) --stdout > $null
    if ($LASTEXITCODE -ne 0) { throw "Parameter compilation failed: $_" }
}
```

No Azure login is needed. Output is discarded because compiled parameters can contain secrets.
[Validation CI](.github/workflows/validate.yml) compiles the same entrypoints and tracked
parameter files. Compilation checks syntax, types and ARM generation, not Azure resource
availability, deployment guards, runtime behavior or idempotency. For documentation-only
changes, check relative links, anchors, example syntax and `git diff --check` offline.

## Generated references

Update the Bicep descriptions and types, then regenerate affected references with a
standalone Bicep CLI supporting `docs generate`. Always name the output file explicitly
to avoid overwriting a README.

```powershell
bicep docs generate .\infra\main.bicep --outfile .\infra\REFERENCE.md
bicep docs generate .\compute\main.bicep --outfile .\compute\REFERENCE.md
bicep docs generate .\image-builder\main.bicep --outfile .\image-builder\REFERENCE.md
bicep docs generate .\image-builder\gallery.bicep --outfile .\image-builder\GALLERY-REFERENCE.md
```
