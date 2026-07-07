# powerbi-pro-guardrailing

PowerShell tooling to **inventory and guardrail Power BI "Pro" workspaces** (workspaces on
shared capacity, i.e. *not* on dedicated Premium/Fabric capacity) across a tenant.

The main script, [`Get-ProWorkspaces.ps1`](./Get-ProWorkspaces.ps1), authenticates with Azure CLI,
enumerates every workspace via the Power BI **admin** REST API, classifies each as **Pro** or
**Premium/Fabric**, and can optionally delete a named workspace behind a safety confirmation.

## Features

- **Azure CLI auth (device-code)** — no browser popup required; reuses an existing `az` session.
- **Admin-scope enumeration** — lists all workspaces in the tenant via `admin/groups`.
- **Capacity classification** — flags each workspace as `Pro` (shared) or `Premium/Fabric`
  (dedicated) using `isOnDedicatedCapacity`.
- **Sensible default filter** — returns only real collaborative Pro workspaces
  (`Type = 'Workspace'`), excluding personal "My workspace" containers and the Admin monitoring
  workspace. Use `-IncludeAll` to see everything.
- **CSV export** — optional `-ExportCsv` output.
- **Guarded delete** — `-Delete` removes a named workspace, protected by `-WhatIf` / `-Confirm`
  (`ConfirmImpact = 'High'`).

## Prerequisites

- [Azure CLI](https://aka.ms/installazurecli) installed and on `PATH`.
- An account with **Fabric Administrator**, **Power BI Administrator**, or **Global Administrator**
  rights (required for the admin-scope API calls).
- PowerShell 7+ (`pwsh`) recommended.

## Usage

```powershell
# List Pro workspaces (default)
.\Get-ProWorkspaces.ps1

# Export the Pro workspaces to CSV
.\Get-ProWorkspaces.ps1 -ExportCsv .\pro-workspaces.csv

# Show ALL workspaces (Pro + Premium/Fabric) with a CapacityType column
.\Get-ProWorkspaces.ps1 -IncludeAll

# Force a fresh device-code sign-in
.\Get-ProWorkspaces.ps1 -Reauth
```

### Deleting a workspace (destructive)

```powershell
# Preview only — makes no changes
.\Get-ProWorkspaces.ps1 -WorkspaceName 'my-workspace' -Delete -WhatIf

# Delete (prompts Y/N before proceeding)
.\Get-ProWorkspaces.ps1 -WorkspaceName 'my-workspace' -Delete
```

> The delete calls `DELETE /v1.0/myorg/groups/{id}` and requires the signed-in account to be an
> **admin of the target workspace**. If it returns 401/403, add the admin as a workspace member
> first.

## Parameters

| Parameter | Description |
|-----------|-------------|
| `-AdminUpn` | Admin UPN to sign in with (default target for the session check). |
| `-IncludeAll` | Return all workspaces (Pro + Premium/Fabric) instead of Pro-only. |
| `-ExportCsv` | Path to export results as CSV. |
| `-Reauth` | Force a fresh Azure CLI sign-in. |
| `-WorkspaceName` | Name of a workspace to target for deletion. |
| `-Delete` | Delete the workspace named by `-WorkspaceName` (supports `-WhatIf`/`-Confirm`). |

## Notes

- "Pro" here means **shared capacity**. A workspace with "pro" in its name that is assigned to a
  Fabric/Premium capacity is classified as `Premium/Fabric`, not `Pro`.
- The script targets `https://analysis.windows.net/powerbi/api` for tokens and the Power BI REST
  endpoints under `https://api.powerbi.com/v1.0/myorg`.
