# Hybrid Identity Lab: Active Directory to Microsoft Entra ID

A home lab that connects an on-premises Windows Server Active Directory domain to Microsoft Entra ID, then adds MFA and role-based access control. Built on a single PC with Hyper-V, using free tiers and personal accounts only.

> All data is fictional. No work systems, real users, tenant identifiers or credentials are included in this repository.

## What this demonstrates

- Designing and building a hybrid identity environment end to end
- Active Directory, DNS and Hyper-V networking fundamentals
- Directory synchronisation with Microsoft Entra Connect Sync (Password Hash Sync, OU-scoped filtering)
- PowerShell automation that is idempotent and keeps secrets out of source control
- MFA and authentication methods policy targeted at AD-synced groups
- Least-privilege access with Entra roles and Azure RBAC
- Cost and safety guardrails: budget alerts first, a break-glass account, redacted evidence

## Architecture

```mermaid
flowchart LR
  subgraph Host["Windows 11 Pro host: Hyper-V, NAT 192.168.50.0/24"]
    DC01["DC01<br/>AD DS + DNS<br/>corp.talallab.internal"]
    SYNC01["SYNC01<br/>Entra Connect Sync<br/>Password Hash Sync + OU filtering"]
  end
  subgraph Cloud["Microsoft Entra ID Free + Azure free account"]
    Entra["Entra tenant<br/>12 synced users, 3 groups"]
    MFA["Authentication methods policy<br/>Authenticator for GG-IT"]
    RBAC["Entra roles + Azure RBAC<br/>Reader for GG-IT on a resource group"]
  end
  SYNC01 -- "LDAP + DNS" --> DC01
  SYNC01 -- "HTTPS 443" --> Entra
  Entra --> MFA
  Entra --> RBAC
```

| Host | IP | Role |
|---|---|---|
| Host PC | 192.168.50.1 | Gateway (NAT to the internet) |
| DC01 | 192.168.50.10 | Domain controller and DNS server |
| SYNC01 | 192.168.50.11 | Microsoft Entra Connect Sync |

## What was built

| Stage | Result |
|---|---|
| Guardrails | Dedicated lab accounts, budget alerts (50/80/100% actual, 100% forecast), cloud-only break-glass admin |
| Infrastructure | Isolated Hyper-V network with NAT, two Windows Server 2025 VMs, checkpoints at each milestone |
| Active Directory | New forest, DNS forwarder, OU tree, 12 fictional users and 3 security groups created by script |
| Directory sync | Entra Connect Sync, Password Hash Sync, sync scoped to two OUs, AD Recycle Bin enabled |
| MFA | Authenticator policy targeted at an AD-synced group, registration tested for three users |
| RBAC | Helpdesk Administrator (Entra role) and Reader on a resource group (Azure RBAC) assigned and tested |

## Key results

- A job title changed in AD appeared in Entra after a delta sync, and a synced user signed in to the cloud with the same password.
- A user created in an excluded OU did not sync; moving it into an included OU made it sync (OU filtering is an include list).
- Group-targeted authentication methods worked, but methods enabled for all users stayed available to everyone, so every enabled method needs reviewing.
- A Helpdesk Administrator could reset a cloud-only user but not a Global Administrator, and could not assign roles. Synced users still had to be reset in AD because password writeback needs a premium licence.
- A user with no Azure role saw no subscription at all (deny by default). An AD group, synced to Entra, controlled access to an Azure resource group.

## Design decisions

- **Static IPs and DC-first DNS.** The lab NAT has no DHCP, and domain members find domain controllers through DNS SRV records, so every member uses the DC for DNS and the DC forwards everything else.
- **UPN suffix.** The internal domain cannot be verified in Entra, so users were given the tenant's verified `onmicrosoft.com` suffix to keep sign-in names identical in both places.
- **Custom Entra Connect install.** Express settings hide the choices that matter; the custom path allowed Password Hash Sync and OU filtering.
- **Dedicated sync account.** The wizard used a purpose-made account with the Hybrid Identity Administrator role, not the break-glass admin.
- **Idempotent provisioning script.** It checks before creating, takes the UPN suffix as a parameter and prompts for the password, so re-runs are safe and nothing secret is committed.

## Challenges and fixes

| Problem | Cause | Fix |
|---|---|---|
| Hypervisor would not start | SVM virtualization disabled in the BIOS | Enabled it and used a full restart |
| VM would not boot the installer | The "press any key" prompt timed out | Pressed a key within the window |
| Wrong sync product installed | Cloud Sync agent instead of Entra Connect Sync | Uninstalled and used the correct installer |
| Script failed on re-run | Session variables lost when the window closed | Saved as a parameterised script file |
| Could not reset a synced user from the cloud | Password owned by AD; writeback needs P1 | Reset on-premises and let hash sync carry it |

## Not implemented

- **Conditional Access.** It needs a premium licence, and the trial asks for a payment method, which breaks this lab's free-tier-only rule. Security Defaults was the enforcement control instead. The policy set that would be built: require MFA for all users, block legacy authentication, require stronger MFA for administrator roles, and exclude the break-glass account from every policy.
- Password writeback and PIM (both need premium licences).

## Evidence

Screenshots are in [`screenshots/`](screenshots/) with tenant details redacted.

![Entra Connect configuration complete](screenshots/03-entra-connect-config-complete.png)
![Synced users in Entra](screenshots/03-entra-users-synced.png)
![Reader assigned to the synced group](screenshots/05-azure-rbac-reader-gg-it.png)

## Repository layout

```
scripts/   New-LabUsers.ps1 and users.csv (fictional data)
docs/      lab-notes.md: step-by-step log, reasoning and problems
screenshots/   redacted evidence
```

## Skills

Active Directory, DNS, Hyper-V, PowerShell, Microsoft Entra ID, Microsoft Entra Connect Sync, hybrid identity, MFA, Azure RBAC, least privilege, documentation.
