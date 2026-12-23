<#
.SYNOPSIS
    Automated MySQL full backup with 7-day retention rotation for OmniStore (Windows Task Scheduler compatible).
.DESCRIPTION
    Reads database configuration from .env, runs mysqldump with --single-transaction --routines --triggers
    --source-data=2 into backups\salinan1_utama\<db>_full_YYYYMMDD_HHMMSS.sql, then copies the dump to
    backups\salinan2_media_lain and backups\salinan3_offsite (3-2-1 simulation) and checks each copy with SHA256.
    Logs to backups\backup_rotate.log. Backups older than RetentionDays (default: 7) are deleted from all three
    folders only after the dump and both copies succeed.
#>
[CmdletBinding()]
param(
    [string]$BackupDir = "",
    [int]$RetentionDays = 7,
    [string]$DbHost = "127.0.0.1",
    [int]$DbPort = 0,
    [string]$DbUser = "root",
    [string]$DbName = "",
    [string]$MysqldumpPath = ""
)

$ErrorActionPreference = "Stop"

if ($RetentionDays -lt 1) {
    throw "RetentionDays must be at least 1 (got: $RetentionDays)."
}

$RepoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($BackupDir)) {
    $BackupDir = Join-Path $RepoRoot "backups"
}
if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}

$CopyDirs = @("salinan1_utama", "salinan2_media_lain", "salinan3_offsite") |
    ForEach-Object { Join-Path $BackupDir $_ }
foreach ($copyDir in $CopyDirs) {
    New-Item -ItemType Directory -Path $copyDir -Force | Out-Null
}

$LogFile = Join-Path $BackupDir "backup_rotate.log"

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$Level = "INFO"
    )
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$ts] [$Level] $Message"
    Write-Host $line
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
}

function Read-DotEnv {
    param([Parameter(Mandatory = $true)][string]$Path)
    $map = @{}
    if (-not (Test-Path -LiteralPath $Path)) {
        return $map
    }
    foreach ($rawLine in Get-Content -LiteralPath $Path -Encoding UTF8) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrEmpty($line) -or $line.StartsWith("#") -or ($line.IndexOf("=") -lt 0)) {
            continue
        }
        $idx = $line.IndexOf("=")
        $key = $line.Substring(0, $idx).Trim()
        $val = $line.Substring($idx + 1).Trim()
        if (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'"))) {
            if ($val.Length -ge 2) {
                $val = $val.Substring(1, $val.Length - 2)
            }
        }
        $map[$key] = $val
    }
    return $map
}

function Test-TcpPort {
    param(
        [Parameter(Mandatory = $true)][string]$TargetHost,
        [Parameter(Mandatory = $true)][int]$Port,
        [int]$TimeoutMs = 600
    )
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($TargetHost, $Port, $null, $null)
        $connected = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($connected -and $client.Connected) {
            $client.EndConnect($iar)
            return $true
        }
        return $false
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function Resolve-Mysqldump {
    param([string]$ExplicitPath)
    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        if (Test-Path -LiteralPath $ExplicitPath) {
            return $ExplicitPath
        }
        throw "mysqldump not found at specified path: $ExplicitPath"
    }

    $cmd = Get-Command mysqldump -ErrorAction SilentlyContinue
    if ($null -ne $cmd) {
        return $cmd.Source
    }

    $laragonDefault = "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysqldump.exe"
    if (Test-Path -LiteralPath $laragonDefault) {
        return $laragonDefault
    }

    $candidates = Get-ChildItem -Path "C:\laragon\bin\mysql\*\bin\mysqldump.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending
    if ($candidates -and $candidates.Count -gt 0) {
        return $candidates[0].FullName
    }

    throw "mysqldump.exe not found. Add MySQL bin to PATH or pass -MysqldumpPath."
}

$envValues = Read-DotEnv -Path (Join-Path $RepoRoot ".env")

if ([string]::IsNullOrWhiteSpace($DbName)) {
    if ($envValues.ContainsKey("MYSQL_DATABASE") -and -not [string]::IsNullOrWhiteSpace($envValues["MYSQL_DATABASE"])) {
        $DbName = $envValues["MYSQL_DATABASE"]
    } else {
        $DbName = "omnistore_db"
    }
}

if ($DbPort -le 0) {
    if (Test-TcpPort -TargetHost $DbHost -Port 3307) {
        $DbPort = 3307
    } elseif ($envValues.ContainsKey("MYSQL_PORT") -and ($envValues["MYSQL_PORT"] -match '^\d+$')) {
        $DbPort = [int]$envValues["MYSQL_PORT"]
    } else {
        $DbPort = 3306
    }
}

$dbPassword = ""
if ($envValues.ContainsKey("MYSQL_ROOT_PASSWORD")) {
    $dbPassword = $envValues["MYSQL_ROOT_PASSWORD"]
} elseif (-not [string]::IsNullOrWhiteSpace($env:MYSQL_PWD)) {
    $dbPassword = $env:MYSQL_PWD
}
if ([string]::IsNullOrWhiteSpace($dbPassword)) {
    Write-Log "MYSQL_ROOT_PASSWORD is missing in .env and MYSQL_PWD is not set." "ERROR"
    exit 1
}

$mysqldumpExe = Resolve-Mysqldump -ExplicitPath $MysqldumpPath
$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$backupFile = Join-Path $CopyDirs[0] ("{0}_full_{1}.sql" -f $DbName, $timestamp)
$pattern = "{0}_full_*.sql" -f $DbName

Write-Log ("Starting full backup of '{0}' ({1}:{2}) -> {3}" -f $DbName, $DbHost, $DbPort, $backupFile)

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$exitCode = 1

try {
    $env:MYSQL_PWD = $dbPassword
    $dumpArgs = @(
        "-h", $DbHost,
        "-P", $DbPort.ToString(),
        "-u", $DbUser,
        "--single-transaction",
        "--routines",
        "--triggers",
        "--source-data=2",
        ("--result-file={0}" -f $backupFile),
        $DbName
    )
    & $mysqldumpExe @dumpArgs
    $exitCode = $LASTEXITCODE
} finally {
    Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
}

$stopwatch.Stop()
$durationSec = [math]::Round($stopwatch.Elapsed.TotalSeconds, 2)

if (($exitCode -ne 0) -or (-not (Test-Path -LiteralPath $backupFile)) -or ((Get-Item -LiteralPath $backupFile).Length -le 0)) {
    if (Test-Path -LiteralPath $backupFile) {
        Remove-Item -LiteralPath $backupFile -Force -ErrorAction SilentlyContinue
    }
    Write-Log ("Backup failed (exit code: {0}, duration: {1}s). Retention cleanup skipped." -f $exitCode, $durationSec) "ERROR"
    exit 1
}

$fileItem = Get-Item -LiteralPath $backupFile
$sizeMB = [math]::Round($fileItem.Length / 1MB, 2)
Write-Log ("Backup completed: {0} ({1} MB in {2}s)" -f $fileItem.Name, $sizeMB, $durationSec)

# Copy to the other two locations and verify each copy before any old backup is removed.
$sourceHash = (Get-FileHash -LiteralPath $backupFile -Algorithm SHA256).Hash
foreach ($copyDir in ($CopyDirs | Select-Object -Skip 1)) {
    $copyName = Split-Path -Leaf $copyDir
    try {
        $target = Join-Path $copyDir $fileItem.Name
        Copy-Item -LiteralPath $backupFile -Destination $target -Force
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $sourceHash) {
            throw "SHA256 mismatch"
        }
        Write-Log ("Copied to {0} (SHA256 match)" -f $copyName)
    } catch {
        Write-Log ("Copy to {0} failed: {1}. Retention cleanup skipped." -f $copyName, $_.Exception.Message) "ERROR"
        exit 1
    }
}

$cutoff = (Get-Date).AddDays(-$RetentionDays)
foreach ($copyDir in $CopyDirs) {
    $copyName = Split-Path -Leaf $copyDir
    $expiredFiles = Get-ChildItem -LiteralPath $copyDir -Filter $pattern -File |
        Where-Object { $_.LastWriteTime -lt $cutoff }

    $deletedCount = 0
    foreach ($oldFile in $expiredFiles) {
        Remove-Item -LiteralPath $oldFile.FullName -Force
        $deletedCount++
        Write-Log ("Rotated {0} (deleted > {1} days): {2}" -f $copyName, $RetentionDays, $oldFile.Name)
    }

    $remainingCount = @(Get-ChildItem -LiteralPath $copyDir -Filter $pattern -File).Count
    Write-Log ("Rotation summary {0}: deleted={1}, remaining={2} (retention={3} days)" -f $copyName, $deletedCount, $remainingCount, $RetentionDays)
}
