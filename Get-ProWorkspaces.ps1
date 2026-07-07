<#
.SYNOPSIS
    Retrieves all Power BI "Pro" workspaces (workspaces NOT on dedicated
    Premium/Fabric capacity) across the organization.

.DESCRIPTION
    Authenticates with Azure CLI (device-code by default, so no browser popup
    is required) and calls the Power BI *admin* REST API to enumerate every
    workspace in the tenant. Workspaces on dedicated capacity
    (Premium / Fabric / Embedded) are classified as "Premium/Fabric" and
    everything else is classified as a "Pro" (shared capacity) workspace.

    The signed-in account needs Fabric Administrator, Power BI Administrator,
    or Global Administrator rights.

.PARAMETER AdminUpn
    The admin user principal name to sign in with.

.PARAMETER IncludeAll
    If set, returns ALL workspaces (Pro + Premium/Fabric) with a
    CapacityType column instead of filtering to Pro only.

.PARAMETER ExportCsv
    Optional path to export the results as a CSV file.

.PARAMETER Reauth
    Force a fresh Azure CLI sign-in even if an existing session is present.

.PARAMETER WorkspaceName
    Name of a specific workspace to target. When combined with -Delete, this
    workspace is deleted. Defaults to 'knaveen-pro-wkspc'.

.PARAMETER Delete
    Delete the workspace named by -WorkspaceName. This is destructive and
    prompts for confirmation (supports -WhatIf and -Confirm).

.EXAMPLE
    .\Get-ProWorkspaces.ps1

.EXAMPLE
    .\Get-ProWorkspaces.ps1 -ExportCsv .\pro-workspaces.csv

.EXAMPLE
    .\Get-ProWorkspaces.ps1 -IncludeAll -ExportCsv .\all-workspaces.csv

.EXAMPLE
    # Preview the delete without making changes
    .\Get-ProWorkspaces.ps1 -WorkspaceName 'knaveen-pro-wkspc' -Delete -WhatIf

.EXAMPLE
    # Delete the workspace (prompts for confirmation)
    .\Get-ProWorkspaces.ps1 -WorkspaceName 'knaveen-pro-wkspc' -Delete
#>

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [string]$AdminUpn = 'admin@MngEnvMCAP145260.onmicrosoft.com',

    [switch]$IncludeAll,

    [string]$ExportCsv,

    [switch]$Reauth,

    [string]$WorkspaceName = 'knaveen-pro-wkspc',

    [switch]$Delete
)

$ErrorActionPreference = 'Stop'
$PowerBiResource = 'https://analysis.windows.net/powerbi/api'

# --- Ensure Azure CLI is available --------------------------------------------
if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI (az) was not found. Install it from https://aka.ms/installazurecli and re-run.'
}

# --- Confirm we are signed in as the expected admin account -------------------
$signedInUser = az account show --query 'user.name' -o tsv 2>$null

if ($Reauth -or [string]::IsNullOrWhiteSpace($signedInUser) -or ($signedInUser -ne $AdminUpn)) {
    Write-Host "Signing in as $AdminUpn (device-code flow)..." -ForegroundColor Cyan
    Write-Host 'A code + URL will appear below. Open the URL, enter the code, and sign in.' -ForegroundColor Yellow
    az login --use-device-code --allow-no-subscriptions | Out-Null
    $signedInUser = az account show --query 'user.name' -o tsv 2>$null
}

Write-Host "Authenticated as: $signedInUser" -ForegroundColor Green

# --- Acquire a Power BI access token ------------------------------------------
$token = az account get-access-token --resource $PowerBiResource --query accessToken -o tsv
if ([string]::IsNullOrWhiteSpace($token)) {
    throw 'Failed to acquire a Power BI access token.'
}
$headers = @{ Authorization = "Bearer $token" }

# --- Page through the admin/groups endpoint -----------------------------------
Write-Host 'Retrieving all workspaces (admin scope)...' -ForegroundColor Cyan
$all = [System.Collections.Generic.List[object]]::new()
$top = 5000
$skip = 0
do {
    $uri = "https://api.powerbi.com/v1.0/myorg/admin/groups?`$top=$top&`$skip=$skip"
    $resp = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get
    if ($resp.value) { $all.AddRange($resp.value) }
    $batch = @($resp.value).Count
    $skip += $top
} while ($batch -eq $top)

# --- Normalize + classify capacity --------------------------------------------
$results = $all | ForEach-Object {
    [pscustomobject]@{
        Name         = $_.name
        Id           = $_.id
        Type         = $_.type
        State        = $_.state
        CapacityType = if ($_.isOnDedicatedCapacity) { 'Premium/Fabric' } else { 'Pro' }
        CapacityId   = $_.capacityId
        IsReadOnly   = $_.isReadOnly
    }
}

# --- Filter to Pro workspaces unless -IncludeAll was requested ----------------
# By default only real collaborative Pro workspaces (Type = 'Workspace' on
# shared capacity) are returned. Personal "My workspace" containers
# (PersonalGroup) and the built-in Admin monitoring workspace are excluded.
if (-not $IncludeAll) {
    $results = $results | Where-Object {
        $_.CapacityType -eq 'Pro' -and $_.Type -eq 'Workspace'
    }
}

$results = $results | Sort-Object Name

Write-Host ("Found {0} workspace(s)." -f @($results).Count) -ForegroundColor Green
$results | Format-Table -AutoSize

# --- Optional CSV export ------------------------------------------------------
if ($ExportCsv) {
    $results | Export-Csv -Path $ExportCsv -NoTypeInformation -Encoding UTF8
    Write-Host "Exported results to $ExportCsv" -ForegroundColor Green
}

# --- Optional delete of a named workspace -------------------------------------
if ($Delete) {
    # Look up the target across ALL workspaces (not just the filtered Pro list).
    $target = $all | Where-Object { $_.name -eq $WorkspaceName }

    if (-not $target) {
        Write-Warning "No workspace named '$WorkspaceName' was found. Nothing deleted."
    }
    elseif (@($target).Count -gt 1) {
        Write-Warning "Multiple workspaces named '$WorkspaceName' were found. Refusing to delete ambiguous matches:"
        $target | Select-Object name, id, type, state | Format-Table -AutoSize
    }
    else {
        $wsId = $target.id
        Write-Host "Target workspace: $WorkspaceName ($wsId)" -ForegroundColor Yellow
        if ($PSCmdlet.ShouldProcess("$WorkspaceName ($wsId)", 'Delete Power BI workspace')) {
            # Standard workspace delete; caller must be an admin of the workspace.
            $deleteUri = "https://api.powerbi.com/v1.0/myorg/groups/$wsId"
            Invoke-RestMethod -Uri $deleteUri -Headers $headers -Method Delete
            Write-Host "Deleted workspace '$WorkspaceName' ($wsId)." -ForegroundColor Green
        }
    }
}

# Return objects to the pipeline for further processing.
$results
