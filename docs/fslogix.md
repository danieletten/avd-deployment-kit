# FSLogix profiles on Azure Files

Use this guide for the Core-managed profiles share and independent Compute batches.
Keep desktop access limited to pilot users until two ordinary users have demonstrated
profile persistence and isolation. A successful stack deployment checks neither.

## Configure the profiles share

[Core storage](../infra/modules/storage.bicep) creates an account and one SMB share when
`storage.deployFslogix` is true. Set the account name, SKU, quota and public access in
the [Core profile](../infra/README.md#core-profiles). Premium SKUs use `FileStorage`,
standard SKUs use `StorageV2`. The share defaults to `profiles`.

| Core example | SKU | Quota | Deleted-share retention | Snapshot backup |
| --- | --- | --- | --- | --- |
| `dev`, `dev-*` | `Premium_LRS` | 100 GiB | 7 days | Off |
| `prod-*` | `Premium_ZRS` | 200 GiB | 30 days | Daily |
| `alz-*`, `brownfield` | `Premium_ZRS` | 200 GiB | 7 days | Off |

Size provisioned capacity for concurrent sign-ins, growth and snapshots. Review
[backup and restore limits](architecture.md#backup-and-recovery) before relying on recovery.
Changing the account, share name or directory layout requires a separate data migration.
Removing storage from a managed stack can delete the account and its snapshots.

Copy Core's `fslogixProfilesShareUncPath` to Compute's `profilesShareUncPath`.
Use the exact normal file endpoint including the cloud suffix. For example, encode
`\\account.file.core.windows.net\profiles` as `'\\\\account.file.core.windows.net\\profiles'`
in Bicep. A mapped drive, private-link alias or subdirectory is unsuitable.

If Core omits storage, the output is empty. An empty Compute input skips bootstrap.
For externally managed profiles, supply storage, authentication, permissions and client
settings through the external owner. Never clear a required UNC to bypass a failure.

## Identity and authentication

Match `identityProvider` across Core and Compute. The join operation and Azure Files
authentication method determine which client settings you must supply.

| Provider | Compute join | Core Files option | Additional requirements |
| --- | --- | --- | --- |
| `EntraID` | Microsoft Entra join | `AADKERB` | Complete tenant setup below. Compute writes both Kerberos client values. |
| `EntraIDKerberos` | AD domain join | `AADKERB` | Establish Entra hybrid join and both client values externally. AD join alone is insufficient. |
| `ADDS` | AD domain join | `AD` | Register the account in AD DS, supply matching `storage.adProperties` and maintain its directory credentials. |
| `EntraDS` | Managed domain join | `AADDS` | Configure Microsoft Entra Domain Services and confirm domain connectivity and identity synchronization. |

For all domain joins, configure domain DNS, domain controller reachability, a delegated
join account and the [secure domain password](../compute/README.md#deploy).
Verify the [Azure Files identity prerequisites](https://learn.microsoft.com/azure/storage/files/storage-files-active-directory-overview)
for your directory and cloud. The directory owner handles storage account registration and user synchronization.

### Manual Entra Kerberos setup

For both `AADKERB` paths, verify Kerberos is enabled on the deployed account. Have the
identity administrator complete the [Microsoft setup procedure](https://learn.microsoft.com/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable)
for that account before the first profile test.

1. Check supported OS builds and cumulative updates. Cloud-only users require supported
   Windows 11 or Windows Server 2025 builds in Azure Public. Check AD synchronization
   prerequisites for hybrid identities.
2. Grant tenant admin consent to the generated `[Storage Account] <account>.file.core.windows.net`
   application for `openid`, `profile` and `User.Read`.
3. For cloud-only users, append `kdc_enable_cloud_group_sids` to the application's
   manifest `tags`. Preserve existing tags and check the
   [combined limit of 1,010 group SIDs](https://learn.microsoft.com/entra/identity/authentication/kerberos#group-sid-limit-in-entra-kerberos-preview).
4. With Private Link, preserve existing `identifierUris` and add the private FQDN
   (`<account>.privatelink.file.core.windows.net` in Azure Public) and the documented
   HOST, CIFS and HTTP variants. Follow the [Private Link authentication instructions](https://learn.microsoft.com/troubleshoot/azure/azure-storage/files/security/files-troubleshoot-smb-authentication#error-1326---the-username-or-password-is-incorrect-when-using-private-link).
   DNS registration alone leaves these identifiers unconfigured.
5. Azure Files Kerberos cannot satisfy an MFA prompt. Have the security owner exclude
   only this storage application from applicable MFA requirements as documented.
   Retain MFA for AVD and other applications. Review device and session restrictions.

Consent, manifest updates, Conditional Access and credential maintenance are manual.

## Private connectivity

All examples disable public storage access. Core needs a private endpoint subnet even
when AVD Private Link is off. Check [DNS ownership](../infra/README.md#private-dns-ownership)
and confirm the file endpoint connection is approved. Verify private resolution from
each host subnet and the administration network, including any custom forwarders.
Allow SMB over TCP 445 and the required Entra/KDC or domain services traffic.

Run these checks on a session host in the pilot user's session, substituting the
hostname from the UNC. For Kerberos, request the ticket for that same name.

```powershell
$fileServer = '<account>.file.core.windows.net'
Resolve-DnsName $fileServer
Test-NetConnection $fileServer -Port 445
klist get "cifs/$fileServer"
```

Expect the private endpoint IP, a successful TCP test and a user ticket. Clear any
test connection authenticated with storage keys before testing user access.

## Share authorization

Use a dedicated Entra security group for `rbac.avdUsersGroupObjectId` with
`rbac.principalType` set to `Group`. Core grants **Storage File Data SMB Share Contributor**
on the configured share. The same principal receives desktop and applicable VM login
grants. Manage a different profile-only group externally if needed.

Verify the actual scope and inherited grants. An empty principal skips this grant.
A prior account-level grant remains a separate access path until explicitly addressed.
Allow [share RBAC](https://learn.microsoft.com/azure/storage/files/storage-files-identity-assign-share-level-permissions)
to propagate and sign in again after membership or ticket changes.

`storage.defaultSharePermission` defaults to `None`. Core enforces `None` for `AADKERB`.
For `AD` and `AADDS`, use `StorageFileDataSmbShareReader` or `StorageFileDataSmbShareContributor`
only for a reviewed requirement such as unsynchronized identities or computer accounts.
A default grants access to **all authenticated identities across the account's shares**
and can exceed a narrower explicit grant. Never broaden it to troubleshoot authentication.

## Directory and file isolation

Before users sign in, a separately authorized administrator must set the root permissions.
The kit does not apply ACLs. Use the [FSLogix permissions guidance](https://learn.microsoft.com/fslogix/how-to-configure-storage-permissions)
and the [Azure Files ACL tools for your identity model](https://learn.microsoft.com/azure/storage/files/storage-files-identity-configure-file-level-permissions).
Cloud-only ACL administration requires the Azure portal or `RestSetAcls`. Explorer and
`icacls` are unsuitable for that path.

| Principal | Permission | Applies to |
| --- | --- | --- |
| FSLogix users group | Modify | This folder only |
| CREATOR OWNER | Modify | Subfolders and files only |
| Dedicated administrators group | Full Control | This folder, subfolders and files |

Review inherited permissions and remove broad entries that expose another user's
container. Check ownership and effective rights on newly created directories.
Never distribute account keys or grant Elevated Contributor to profile users.
A successful share mount says nothing about cross-user isolation.

## Session-host bootstrap

**Use fresh hosts.** `DeleteLocalProfileWhenVHDShouldApply` can delete local user data
at sign-in. Preserve existing profiles before any transition. The fixed username-first
directory naming can also prevent discovery of an older layout.

The image must provide a supported FSLogix Apps installation with `frxsvc` running.
Keep workload paths out of the image. [Compute](../compute/modules/session-hosts.bicep)
embeds the [bootstrap script](../compute/scripts/configure-fslogix.ps1) in the Windows
Custom Script Extension `FSLogixBootstrap`. It runs as LocalSystem without storage
credentials. The script updates missing or different values in the 64-bit HKLM view,
writes `Enabled` last and checks each type and value.

| Under `HKLM\SOFTWARE\FSLogix\Profiles` | Type | Data |
| --- | --- | --- |
| `VHDLocations` | REG_SZ | Exact Core share UNC |
| `VolumeType` | REG_SZ | `vhdx` |
| `DeleteLocalProfileWhenVHDShouldApply` | REG_DWORD | `1` |
| `FlipFlopProfileDirectoryName` | REG_DWORD | `1` |
| `Enabled` | REG_DWORD | `1` |

Only `EntraID` with a nonempty UNC gets these additional REG_DWORD values set to `1`.

- `HKLM\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters\CloudKerberosTicketRetrievalEnabled`
- `HKLM\SOFTWARE\Policies\Microsoft\AzureADAccount\LoadCredKeyFromProfile`

A missing or stopped service or registry verification failure fails the VM module
before initial registration. Keep failed hosts out of service. Complete any required
policy refresh or maintenance reboot before testing Kerberos.

Unchanged extension settings do not force a rerun. A changed script, UNC or join path
can trigger another run. Removing bootstrap does not undo registry writes. Assign one
owner per setting to prevent Intune or Group Policy drift. Manage other policies
externally, keep identity token roaming disabled and leave the four lock/reattach
retry settings at FSLogix defaults (`LockedRetryCount`, `LockedRetryInterval`,
`ReAttachRetryCount`, `ReAttachIntervalSeconds`). Bootstrap configures no ODFC,
size or redirection policy.

## Operational validation

1. On every host, confirm extension success, FSLogix version, running `frxsvc` and
   the effective values above after policy refresh. Compare `VHDLocations` with Core.
2. Use a new ordinary pilot user without an existing local profile. Check DNS, SMB,
   the user ticket and access to the intended share. Inspect
   `C:\ProgramData\FSLogix\Logs\Profile` for the actual VHDX creation and attachment.
   A desktop session can still use a local or temporary profile.
3. Save a harmless test file in the profile. Sign out completely, verify clean detach,
   then sign in again, preferably on another host. Confirm the same VHDX reattaches
   and the file persists.
4. Sign in as a second pilot user. Verify that user cannot read or modify the first
   user's container. Review logs after both sign-outs. Never delete existing profiles
   to perform these checks.

| Symptom | Check first |
| --- | --- |
| No private IP or TCP connection | Endpoint approval, zone group or policy remediation, VNet links, forwarding and port 445 |
| No CIFS ticket | Device join, client policies, application identifiers, consent, group SIDs and Conditional Access |
| Access denied after authentication | Share scope, group propagation, cached connections, then effective directory ACLs |
| Share accessible but profile missing | Service state, registry types, path, directory layout, locks, free capacity and [FSLogix logs](https://learn.microsoft.com/fslogix/troubleshooting-events-logs-diagnostics) |
