# Restore-NSGRules.ps1
param(
    [Parameter(Mandatory = $true)]
    [string]$InputFile,
    
    [Parameter(Mandatory = $true)]
    [string]$BackupPath,
    
    [Parameter(Mandatory = $false)]
    [string]$RuleName = "OUTBOUND",
    
    [Parameter(Mandatory = $false)]
    [switch]$WhatIf
)

# Read NSG list from file
if (-not (Test-Path $InputFile)) {
    Write-Host "✗ File not found: $InputFile" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path $BackupPath)) {
    Write-Host "✗ Backup directory not found: $BackupPath" -ForegroundColor Red
    exit 1
}

$lines = Get-Content $InputFile | Where-Object { $_ -and $_ -notmatch '^\s*#' }
$nsgsToRestore = @()

foreach ($line in $lines) {
    $parts = $line -split ',' | ForEach-Object { $_.Trim() }
    if ($parts.Count -eq 2) {
        $nsgsToRestore += @{
            Name          = $parts[0]
            ResourceGroup = $parts[1]
        }
    }
}

Write-Host "Restoring rule to $($nsgsToRestore.Count) NSG(s)...`n" -ForegroundColor Cyan

if (-not $WhatIf) {
    Write-Host "⚠ WARNING: This will restore rule '$RuleName' to NSGs from backups." -ForegroundColor Yellow
    $confirm = Read-Host "Continue? (yes/no)"
    if ($confirm -ne "yes") {
        Write-Host "✗ Cancelled" -ForegroundColor Red
        exit 0
    }
    Write-Host ""
}

# Process each NSG
$results = @()

foreach ($nsgInfo in $nsgsToRestore) {
    $nsgName = $nsgInfo.Name
    $rgName = $nsgInfo.ResourceGroup
    
    Write-Host "Processing: $nsgName (RG: $rgName)" -ForegroundColor Cyan
    
    try {
        # Find most recent backup for this NSG
        $backupFile = Get-ChildItem -Path $BackupPath -Filter "$nsgName`_backup_*.json" | 
        Sort-Object LastWriteTime -Descending | 
        Select-Object -First 1
        
        if (-not $backupFile) {
            Write-Host "  ✗ No backup found`n" -ForegroundColor Red
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "NoBackup"
            }
            continue
        }
        
        Write-Host "  Using backup: $($backupFile.Name)" -ForegroundColor Gray
        
        # Load backup
        $backupNsg = Get-Content $backupFile.FullName | ConvertFrom-Json
        
        # Find rule in backup
        $ruleToRestore = $backupNsg.SecurityRules | Where-Object { $_.Name -eq $RuleName }
        
        if (-not $ruleToRestore) {
            Write-Host "  ⚠ Rule '$RuleName' not found in backup`n" -ForegroundColor Yellow
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "RuleNotInBackup"
            }
            continue
        }
        
        Write-Host "  → Rule: Priority $($ruleToRestore.Priority), $($ruleToRestore.Direction)" -ForegroundColor Gray
        
        if ($WhatIf) {
            Write-Host "  [WHATIF] Would restore rule`n" -ForegroundColor Magenta
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "WouldRestore"
            }
        }
        else {
            # Get current NSG
            $nsg = Get-AzNetworkSecurityGroup -Name $nsgName -ResourceGroupName $rgName -ErrorAction Stop
            
            # Add rule back
            Add-AzNetworkSecurityRuleConfig -NetworkSecurityGroup $nsg `
                -Name $ruleToRestore.Name `
                -Priority $ruleToRestore.Priority `
                -Direction $ruleToRestore.Direction `
                -Access $ruleToRestore.Access `
                -Protocol $ruleToRestore.Protocol `
                -SourceAddressPrefix $ruleToRestore.SourceAddressPrefix `
                -SourcePortRange $ruleToRestore.SourcePortRange `
                -DestinationAddressPrefix $ruleToRestore.DestinationAddressPrefix `
                -DestinationPortRange $ruleToRestore.DestinationPortRange | Out-Null
            
            Set-AzNetworkSecurityGroup -NetworkSecurityGroup $nsg | Out-Null
            
            Write-Host "  ✓ Rule restored`n" -ForegroundColor Green
            
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "Restored"
            }
        }
    }
    catch {
        Write-Host "  ✗ Failed: $_`n" -ForegroundColor Red
        $results += [PSCustomObject]@{
            NSG           = $nsgName
            ResourceGroup = $rgName
            Status        = "Failed"
        }
    }
}

# Summary
Write-Host "======================================" -ForegroundColor Cyan
Write-Host "Restore Summary" -ForegroundColor Cyan
Write-Host "======================================`n" -ForegroundColor Cyan
$results | Format-Table -AutoSize

if ($WhatIf) {
    Write-Host "⚠ WhatIf mode - no changes made`n" -ForegroundColor Magenta
}