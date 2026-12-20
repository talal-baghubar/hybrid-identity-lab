# Hybrid Identity Lab: Lab Notes

A running log of what was built, why, what went wrong and how it was fixed. All data is fictional. Tenant names, IDs, device names and passwords are deliberately left out of this repository.

## Goal

Build a hybrid identity environment: a local Windows Server Active Directory domain synchronised to Microsoft Entra ID, with MFA and role-based access control, using free tiers and personal accounts only.

## Environment

- Host: Windows 11 Pro PC, Hyper-V, VMs stored on a separate drive
- Network: isolated Hyper-V internal switch with NAT (192.168.50.0/24); the host is the gateway
- Domain: `corp.talallab.internal` (Windows Server 2025 evaluation, functional level Windows2025Domain)
- Cloud: Azure free account and its Entra ID tenant (Entra ID Free), monthly budget alerts configured before anything else

| Host | IP | DNS | Role |
|---|---|---|---|
| Host PC | 192.168.50.1 | n/a | Gateway (NAT) |
| DC01 | 192.168.50.10 | 127.0.0.1 | Domain controller and DNS server |
| SYNC01 | 192.168.50.11 | 192.168.50.10 | Microsoft Entra Connect Sync |

## Phase 0: Accounts and guardrails

- Created a dedicated lab Microsoft account (MFA enabled) and an Azure free account
- Created a monthly budget with email alerts at 50%, 80% and 100% actual plus 100% forecasted. Budgets only alert; they do not stop spending
- Created a cloud-only break-glass Global Administrator for emergencies. It is excluded from any future Conditional Access policy
- Created this GitHub repository with `.gitignore`, and cloned it locally

## Phase 1: Hyper-V and the domain controller

What was done (GUI and PowerShell):
- Enabled Hyper-V (Windows Features / `Enable-WindowsOptionalFeature`)
- Created an Internal virtual switch and a NAT (`New-VMSwitch`, `New-NetIPAddress`, `New-NetNat`). The NAT gives the VMs internet access through the host without exposing them to the home network
- Built DC01 (Generation 2, 2 vCPU, 4 GB fixed memory, 60 GB dynamic disk), installed Windows Server Standard Evaluation with Desktop Experience
- Set a static IP, renamed the server, took checkpoints on the host

Why:
- Static IPs because the NAT provides no DHCP; a lab VM without one gets a 169.254.x.x (APIPA) address, which means "DHCP failed"
- Fixed memory is more predictable for server roles
- Checkpoints are taken from the host, never inside the VM, and are not backups

Problems and fixes:
- Hypervisor not running: `systeminfo` showed virtualization disabled in firmware. Cause: SVM Mode was off in the BIOS. Fix: enabled it. Note: the hypervisor only loads at boot, and a full restart is needed rather than a Fast Startup shutdown. The setting was still enabled after later full shutdowns
- VM would not boot from the ISO: the "press any key to boot from CD" prompt had timed out. Generation 2 firmware screens have no mouse support
- Windows Update and automatic checkpoints: disabled automatic checkpoints to stop silent disk growth

## Phase 2: Active Directory

What was done:
- Installed the AD DS role and promoted DC01 to the first domain controller of a new forest (`Install-ADDSForest`, with DNS)
- Added an alternate UPN suffix (the tenant's `onmicrosoft.com` domain). Entra only accepts verified domain suffixes, and `.internal` can never be verified
- Created the OU structure: `Lab > Users > IT / Finance / HR`, `Lab > Groups`, `Lab > Computers`, `Lab > NoSync`
- Created 12 fictional users and 3 security groups (`GG-IT`, `GG-Finance`, `GG-HR`) with `scripts/New-LabUsers.ps1` and `scripts/users.csv`
- Built SYNC01 the same way as DC01, set its DNS to DC01, joined it to the domain through the GUI (`sysdm.cpl`), and moved its computer account into `Lab > Computers`
- Created the DNS forwarder on DC01 (`1.1.1.1`) so lab machines can resolve internet names

Why:
- AD finds every service through DNS SRV records, so domain members must use the DC for DNS. Public DNS knows nothing about the internal domain
- A forwarder handles names the DC does not own
- OUs are the unit for Group Policy, delegation and Entra Connect sync filtering
- The provisioning script is idempotent (it checks whether a user exists first), takes the UPN suffix as a parameter and prompts for the password, so no secrets or tenant names are stored in the repository

Problems and fixes:
- Pasted the script into the console instead of saving it as a file, so it only worked because the session variables were still set. Saved it as a `.ps1` file
- Script re-run failed with an empty `UpnSuffix`: session variables are lost when the window closes. Read the value back with `(Get-ADForest).UPNSuffixes[0]`
- New computer accounts land in the default `Computers` container, not custom OUs; moved SYNC01 manually

## Phase 3: Microsoft Entra Connect Sync

What was done:
- Created a dedicated cloud account for the sync wizard with the Hybrid Identity Administrator role, instead of using the break-glass account
- Installed Entra Connect Sync (custom installation): Password Hash Synchronization, OU filtering to `Lab > Users` and `Lab > Groups`
- Enabled the AD Recycle Bin after the wizard recommended it
- Tests: changed a job title in AD and ran a delta sync (`Start-ADSyncSyncCycle -PolicyType Delta`); the change appeared in Entra. A user created in `Lab > NoSync` did not sync; after moving it into `Lab > Users > IT` it did. A synced user signed in to the cloud with the same password

Why:
- Password Hash Sync sends a hash of the password hash, not the password, so users have one password across both environments and cloud sign-in survives an on-premises outage
- OU filtering is an include list: only ticked OUs sync, so `Computers` and `NoSync` stay on-premises
- `mS-DS-ConsistencyGuid` is the source anchor that links each AD object to its Entra object

Problems and fixes:
- Launched the Cloud Sync provisioning agent installer by mistake (a different product from Entra Connect Sync). Uninstalled it and installed `AzureADConnect.msi`

## Phase 4: MFA and authentication methods

What was done:
- Reviewed Security Defaults (enabled)
- Enabled Microsoft Authenticator for the synced AD group `GG-IT`; SMS disabled; passkey and software OATH tokens were enabled for all users
- Registered MFA for three users and compared what each could register

Results:
- IT users could register Microsoft Authenticator push, and one also registered a device-bound passkey
- A Finance user (not in `GG-IT`) could register only a code-based (TOTP) authenticator

Findings:
- A method enabled tenant-wide stays available to everyone regardless of group targeting, so every enabled method should be reviewed
- Registering a method is not the same as enforcing MFA
- Synced users' passwords are owned by AD; a forgotten password was reset on the domain controller and reached Entra through hash sync

## Phase 5: Role-based access control

Two separate systems were tested: Entra roles (the directory) and Azure RBAC (resources).

Entra role:
- Assigned Helpdesk Administrator to a synced IT user and created a cloud-only test user
- The role could reset the cloud-only user's password
- It could not reset a Global Administrator's password, and it could not assign roles
- It could not reset a synced user's password: that needs password writeback (a P1 feature) because AD owns the password. The reset was done on-premises instead

Azure RBAC:
- Created an empty resource group (no cost) and assigned the Reader role to the synced AD group `GG-IT` at resource-group scope
- An IT user could open the resource group; a user with no Azure role saw no subscription at all (deny by default)

Findings:
- Entra roles manage the directory and Azure RBAC manages resources; neither grants the other
- An AD group, synced to Entra, now controls access to Azure resources

## Conditional Access (designed, not implemented)

Conditional Access needs a premium licence. The Entra ID P2 trial now asks for a payment method, and the lab rule is free tier only, so it was not activated. Security Defaults is the enforcement control instead. Policies that would be built:

1. Require MFA for all users
2. Block legacy authentication
3. Require stronger MFA for administrator roles
4. Exclude the break-glass account from every policy

## Not tested

- What happens in Entra when a synced user is moved out of a synced OU (expected: soft delete)
- A Reader attempting a write on the resource group (expected: authorization error)
- DNS failure exercises (querying the domain against a public resolver)

## Skills shown

Active Directory, DNS, Hyper-V networking (switches, NAT), PowerShell automation, Microsoft Entra Connect Sync, hybrid identity, MFA and authentication methods, Entra roles and Azure RBAC, least privilege, evidence handling and redaction.

## Screenshots

| File | What it shows |
|---|---|
| `02-ad-ou-structure.png` | AD OU tree |
| `03-entra-connect-config-complete.png` | Entra Connect configuration complete |
| `03-sync-service-manager-operations.png` | Successful sync operations |
| `03-entra-users-synced.png` | Synced users in Entra (On-premises sync enabled) |
| `04-mfa-it-user-lnasser.png` | IT user with push MFA |
| `04-mfa-it-user-passkey.png` | IT user with push and passkey |
| `04-mfa-finance-user-totp.png` | Non-IT user limited to a code-based method |
| `05-entra-helpdesk-admin-assignment.png` | Helpdesk Administrator assignment |
| `05-azure-rbac-reader-gg-it.png` | Reader assigned to GG-IT |
| `05-reader-can-open-resource-group.png` | Reader can open the resource group |
| `05-no-assignment-no-access.png` | User with no role sees no subscription |
