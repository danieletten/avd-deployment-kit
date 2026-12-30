# Changelog

## Unreleased

### Changes

- Consolidated [Core and Compute maintenance](docs/core-redeployment.md),
  [session host maintenance](docs/session-host-maintenance.md) and [monitoring](docs/monitoring-foundation.md).
  Both optional utilities now share the [tools guide](tools/README.md).
- Consolidated [Image Builder deployment](image-builder/README.md),
  [customization](image-builder/CUSTOMIZATIONS.md) and [image releases](docs/image-lifecycle.md).
  The guides and configuration use Productivity and Engineering.
- Consolidated the [architecture](docs/architecture.md), [Core](infra/README.md) and
  [Compute](compute/README.md) guides. See [FSLogix](docs/fslogix.md) for profile
  access and validation, App Attach (under development, not included in this release)
  and [Contributing](CONTRIBUTING.md#local-compilation-checks) for local compilation.
- Reworked the public README and added a [standalone development Quickstart](docs/quickstart.md)
  covering Core preview, session-host sign-in, FSLogix verification, and cleanup.
- Native Azure CLI for Core and Azure PowerShell for Compute are the supported deployment
  procedures. The kit does not require the [optional operator utilities](tools/README.md).
