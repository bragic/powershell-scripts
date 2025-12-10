# Backup-NSGs.ps1
param(
    [Parameter(Mandatory = $true)]
    [string]$InputFile,
    
    [Parameter(Mandatory = $false)]
    [string]$BackupPath = ".\NSG-Backups"
)

# Create backup directory
if (-not (Test-Path $BackupPath)) {
    New-Item -ItemType Directory -Path $BackupPath -Force | Out-Null
    Write-Host "✓ Created backup directory: $BackupPath`n" -ForegroundColor Green
}

# Read NSG list from file
if (-not (Test-Path $InputFile)) {
    Write-Host "✗ File not found: $InputFile" -ForegroundColor Red
    exit 1
}

$lines = Get-Content $InputFile | Where-Object { $_ -and $_ -notmatch '^\s*#' }
$nsgsToBackup = @()

foreach ($line in $lines) {
    $parts = $line -split ',' | ForEach-Object { $_.Trim() }
    if ($parts.Count -eq 2) {
        $nsgsToBackup += @{
            Name          = $parts[0]
            ResourceGroup = $parts[1]
        }
    }
}

Write-Host "Backing up $($nsgsToBackup.Count) NSG(s)...`n" -ForegroundColor Cyan

# Backup each NSG
$results = @()

foreach ($nsgInfo in $nsgsToBackup) {
    $nsgName = $nsgInfo.Name
    $rgName = $nsgInfo.ResourceGroup
    
    Write-Host "Processing: $nsgName (RG: $rgName)" -ForegroundColor Cyan
    
    try {
        $nsg = Get-AzNetworkSecurityGroup -Name $nsgName -ResourceGroupName $rgName -ErrorAction Stop
        
        # Create backup filename
        $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
        $backupFileName = "$nsgName`_backup_$timestamp.json"
        $backupFilePath = Join-Path $BackupPath $backupFileName
        
        # Save backup
        $nsg | ConvertTo-Json -Depth 10 | Out-File -FilePath $backupFilePath -Encoding UTF8
        
        Write-Host "  ✓ Saved: $backupFileName" -ForegroundColor Green
        Write-Host "  Rules: $($nsg.SecurityRules.Count)`n" -ForegroundColor Gray
        
        $results += [PSCustomObject]@{
            NSG           = $nsgName
            ResourceGroup = $rgName
            Status        = "Success"
            BackupFile    = $backupFileName
            RuleCount     = $nsg.SecurityRules.Count
        }
    }
    catch {
        Write-Host "  ✗ Failed: $_`n" -ForegroundColor Red
        $results += [PSCustomObject]@{
            NSG           = $nsgName
            ResourceGroup = $rgName
            Status        = "Failed"
            BackupFile    = $null
            RuleCount     = 0
        }
    }
}

# Summary
Write-Host "======================================" -ForegroundColor Cyan
Write-Host "Backup Summary" -ForegroundColor Cyan
Write-Host "======================================`n" -ForegroundColor Cyan
$results | Format-Table -AutoSize

$successCount = ($results | Where-Object { $_.Status -eq 'Success' }).Count
Write-Host "Backups saved to: $BackupPath" -ForegroundColor Green
Write-Host "Success: $successCount / $($results.Count)`n" -ForegroundColor Gray