<#
.SYNOPSIS
    Automated MySQL full backup with 7-day retention rotation for OmniStore (Windows Task Scheduler compatible).
.DESCRIPTION
    Reads database configuration from .env, runs mysqldump with --single-transaction --routines --triggers
    --source-data=2 into backups\<db>_full_YYYYMMDD_HHMMSS.sql, logs execution to backups\backup_rotate.log,
    and deletes scheduled backups older than RetentionDays (default: 7) only after a verified successful backup.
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
$backupFile = Join-Path $BackupDir ("{0}_full_{1}.sql" -f $DbName, $timestamp)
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

$cutoff = (Get-Date).AddDays(-$RetentionDays)
$expiredFiles = Get-ChildItem -LiteralPath $BackupDir -Filter $pattern -File |
    Where-Object { $_.LastWriteTime -lt $cutoff }

$deletedCount = 0
foreach ($oldFile in $expiredFiles) {
    Remove-Item -LiteralPath $oldFile.FullName -Force
    $deletedCount++
    Write-Log ("Rotated (deleted > {0} days): {1}" -f $RetentionDays, $oldFile.Name)
}

$remainingCount = (Get-ChildItem -LiteralPath $BackupDir -Filter $pattern -File).Count
Write-Log ("Rotation summary: deleted={0}, remaining={1} (retention={2} days)" -f $deletedCount, $remainingCount, $RetentionDays)
