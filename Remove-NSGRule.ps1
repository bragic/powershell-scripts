# Remove-NSGRules.ps1
param(
    [Parameter(Mandatory = $true)]
    [string]$InputFile,
    
    [Parameter(Mandatory = $false)]
    [string]$RuleName = "OUTBOUND",
    
    [Parameter(Mandatory = $false)]
    [int]$RulePriority = 4000,
    
    [Parameter(Mandatory = $false)]
    [switch]$WhatIf
)

# Read NSG list from file
if (-not (Test-Path $InputFile)) {
    Write-Host "✗ File not found: $InputFile" -ForegroundColor Red
    exit 1
}

$lines = Get-Content $InputFile | Where-Object { $_ -and $_ -notmatch '^\s*#' }
$nsgsToProcess = @()

foreach ($line in $lines) {
    $parts = $line -split ',' | ForEach-Object { $_.Trim() }
    if ($parts.Count -eq 2) {
        $nsgsToProcess += @{
            Name          = $parts[0]
            ResourceGroup = $parts[1]
        }
    }
}

Write-Host "Processing $($nsgsToProcess.Count) NSG(s)...`n" -ForegroundColor Cyan

if (-not $WhatIf) {
    Write-Host "⚠ WARNING: This will remove rule '$RuleName' (Priority: $RulePriority) from NSGs." -ForegroundColor Yellow
    $confirm = Read-Host "Continue? (yes/no)"
    if ($confirm -ne "yes") {
        Write-Host "✗ Cancelled" -ForegroundColor Red
        exit 0
    }
    Write-Host ""
}

# Process each NSG
$results = @()

foreach ($nsgInfo in $nsgsToProcess) {
    $nsgName = $nsgInfo.Name
    $rgName = $nsgInfo.ResourceGroup
    
    Write-Host "Processing: $nsgName (RG: $rgName)" -ForegroundColor Cyan
    
    try {
        $nsg = Get-AzNetworkSecurityGroup -Name $nsgName -ResourceGroupName $rgName -ErrorAction Stop
        
        # Find the rule
        $rule = $nsg.SecurityRules | Where-Object { 
            $_.Name -eq $RuleName -and $_.Priority -eq $RulePriority 
        }
        
        if (-not $rule) {
            Write-Host "  ⚠ Rule not found`n" -ForegroundColor Yellow
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "RuleNotFound"
            }
            continue
        }
        
        # Display rule
        Write-Host "  → Rule: Priority $($rule.Priority), $($rule.Direction), $($rule.Access)" -ForegroundColor Gray
        
        if ($WhatIf) {
            Write-Host "  [WHATIF] Would remove rule`n" -ForegroundColor Magenta
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "WouldRemove"
            }
        }
        else {
            # Remove the rule
            $nsg.SecurityRules.Remove($rule)
            Set-AzNetworkSecurityGroup -NetworkSecurityGroup $nsg | Out-Null
            Write-Host "  ✓ Rule removed`n" -ForegroundColor Green
            
            $results += [PSCustomObject]@{
                NSG           = $nsgName
                ResourceGroup = $rgName
                Status        = "Removed"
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
Write-Host "Removal Summary" -ForegroundColor Cyan
Write-Host "======================================`n" -ForegroundColor Cyan
$results | Format-Table -AutoSize

if ($WhatIf) {
    Write-Host "⚠ WhatIf mode - no changes made`n" -ForegroundColor Magenta
}