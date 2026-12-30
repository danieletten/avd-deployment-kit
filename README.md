# Azure Virtual Desktop Deployment Kit

Deploy Azure Virtual Desktop (AVD) with Bicep, pinned [Azure Verified Modules](https://aka.ms/avm),
and native Azure CLI and PowerShell commands. You choose the configuration and which
resources the workload owns. Shared infrastructure and session hosts can be deployed,
updated, and retired independently.

> **Community project**
>
> The Azure Virtual Desktop Deployment Kit is developed and maintained by Daniel Etten, Cloud Solution Architect at Microsoft, as a personal contribution to the Azure community.
>
> This project is independently maintained and is not an official Microsoft product or service. It is not supported or endorsed by Microsoft.
>
> This is a community preview. Evaluate it in a non-production subscription before considering it for production.

**[Quickstart](docs/quickstart.md)** | **[Architecture](docs/architecture.md)** | **[Documentation](#documentation)**

[![Pooled AVD architecture with two Compute session hosts using Core networking, FSLogix storage and monitoring](docs/images/avd-solution-architecture.png)](docs/images/avd-solution-architecture.svg)

The diagram shows a two-host example. The Quickstart deploys one session host.
App Attach is under development and not included in this release.
[View SVG](docs/images/avd-solution-architecture.svg) · [draw.io source](docs/images/avd-solution-architecture.drawio)

## What the kit deploys

| Component | What it owns |
| --- | --- |
| [Core](infra/README.md) | The host pool, workspace, desktop application group, and configured shared services such as networking, FSLogix storage, encryption, and monitoring. No session-host VMs. |
| [Compute](compute/README.md) | One Deployment Stack per session-host batch. It uses an existing Core host pool and Compute resource group without taking ownership of either. |
| [Image Builder](image-builder/README.md) (optional) | Image build profiles and separate gallery deployments. Compute can also use Marketplace images or approved gallery versions without Image Builder. |
| App Attach (optional, under development) | Not included in this release. Designed as a separate stack for application package storage and optional package registration against an existing host pool. |

Security-focused defaults include scoped role assignments, Trusted Launch for session hosts,
and private access to managed profile storage. [Architecture](docs/architecture.md) explains
the ownership boundaries and the identity and network prerequisites that remain with operators.

## Choose your starting point

| If you want to... | Start here |
| --- | --- |
| Try AVD in a new, standalone development environment | [Quickstart](docs/quickstart.md): one pooled, Microsoft Entra ID-joined Windows 11 multi-session host from Marketplace. |
| Design a standalone workload or use selected existing dependencies | [Core profiles](infra/README.md#core-profiles). The `dev` and `prod-*` profiles and the `brownfield` example use `standalone`; not every standalone profile creates its own network or owns subscription-wide Autoscale RBAC. |
| Integrate with an Azure Landing Zone (ALZ) | [Networking and private DNS](infra/README.md#networking-and-private-dns). The `alz-*` profiles use existing subnets, external monitoring and platform-managed endpoint DNS. `dev-productivity` and `dev-engineering` also use `alzIntegrated`, but Core owns their network and DNS. |
| Add capacity or roll out a different image | [Scale out the current batch](compute/README.md#scale-out) or [deploy a replacement batch](docs/image-lifecycle.md#deploy-a-replacement-compute-batch). |
| Deliver applications separately from the desktop image | App Attach is under development and not included in this release. |

## Project status

This is a configurable baseline, not a production certification. [Validation CI](.github/workflows/validate.yml)
compiles the templates and parameter examples without Azure credentials. Compilation does
not verify identity, network connectivity, user sign-in, or safe redeployment. See the
[runtime qualification checklist](docs/core-redeployment.md#runtime-qualification-required)
and [Unreleased changes](CHANGELOG.md).

## Documentation

- **Configure:** [Core reference](infra/REFERENCE.md) and [Compute reference](compute/REFERENCE.md).
- **Operate:** [Core and Compute lifecycle](docs/core-redeployment.md), [FSLogix](docs/fslogix.md), [session-host maintenance](docs/session-host-maintenance.md),
  [monitoring](docs/monitoring-foundation.md) and [operational queries](docs/avd-operational-queries.md).
- **Utilities:** [Optional operator tools](tools/README.md) are not required for deployment.
- **Extend:** [Image lifecycle](docs/image-lifecycle.md) and [image customization](image-builder/CUSTOMIZATIONS.md).

## Community

See [Contributing](CONTRIBUTING.md) to propose changes and the [security policy](SECURITY.md)
to report a vulnerability privately.

### Acknowledgements

Thanks to the maintainers and contributors of the original
[Azure Virtual Desktop Accelerator](https://github.com/Azure/avdaccelerator), which
inspired this project, and to the [Azure Verified Modules](https://aka.ms/avm) community.

Azure architecture icons are provided by Microsoft and used
in accordance with the [Azure Architecture Icons terms](https://learn.microsoft.com/azure/architecture/icons/).

### License

Released under the [MIT License](LICENSE).
