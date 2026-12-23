<#
.SYNOPSIS
  Runner Tahap 4 (Load & Stress Test JMeter) - OmniStore OMS.

.DESCRIPTION
  Satu skrip untuk: spesifikasi mesin, smoke test, load test, stepped stress test,
  pencatatan metrik MySQL + docker stats selama uji, dan cek konsistensi data pasca-beban.
  Semua hasil disimpan di jmeter/hasil/<mode>_<timestamp>/ (tidak menimpa hasil lama).

.EXAMPLE
  .\jmeter\run_tests.ps1 -Mode smoke                 # 5 thread, 15 detik
  .\jmeter\run_tests.ps1 -Mode load                  # 20 thread, 180 detik (Profil A)
  .\jmeter\run_tests.ps1 -Mode stress                # 10,25,50,100,200 thread x 120 detik (Profil B)
  .\jmeter\run_tests.ps1 -Mode custom -Threads 50 -RampUp 10 -Duration 60
  .\jmeter\run_tests.ps1 -Mode info                  # hanya spesifikasi mesin
  .\jmeter\run_tests.ps1 -Mode consistency           # hanya cek konsistensi data
  # Menembak laptop server lain lewat Wi-Fi/hotspot:
  .\jmeter\run_tests.ps1 -Mode load -HostName 192.168.43.10
#>
param(
    [ValidateSet('info', 'smoke', 'load', 'stress', 'custom', 'consistency')]
    [string]$Mode = 'smoke',
    [int]$Threads = 5,
    [int]$RampUp = 5,
    [int]$Duration = 15,
    [string]$HostName = 'localhost',
    [int]$Port = 8000,
    [int]$LoadThreads = 20,
    [int]$LoadDuration = 180,
    [int[]]$Steps = @(10, 25, 50, 100, 200),
    [int]$StepDuration = 120,
    [int]$CooldownSec = 20,
    [int]$SampleInterval = 10,
    [string]$JMeterHome = 'C:\apache-jmeter-5.6.3',
    [string]$Heap = '-Xms512m -Xmx2g'
)

$ErrorActionPreference = 'Continue'
$JmeterDir = $PSScriptRoot
$RepoRoot = Split-Path $JmeterDir -Parent
$Plan = Join-Path $JmeterDir 'rencana.jmx'
$Stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$OutRoot = Join-Path $JmeterDir "hasil\${Mode}_$Stamp"
New-Item -ItemType Directory -Force -Path $OutRoot | Out-Null

# ---------- Lingkungan: Java, JMeter, Docker ----------
if (-not $env:JAVA_HOME) { $env:JAVA_HOME = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine') }
if ($env:JAVA_HOME) { $env:PATH = (Join-Path $env:JAVA_HOME 'bin') + ';' + $env:PATH }
$dockerBin = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\resources\bin'
if (Test-Path $dockerBin) { $env:PATH = "$dockerBin;" + $env:PATH }
$JMeterBat = Join-Path $JMeterHome 'bin\jmeter.bat'
if (-not (Test-Path $JMeterBat)) { Write-Error "jmeter.bat tidak ditemukan di $JMeterBat (gunakan -JMeterHome)"; exit 1 }
$env:HEAP = $Heap

# ---------- Helper MySQL (lewat docker exec, tanpa mysql client di host) ----------
function Get-EnvValue($key, $default) {
    $f = Join-Path $RepoRoot '.env'
    if (Test-Path $f) {
        $m = Select-String -Path $f -Pattern "^\s*$key\s*=\s*(.*)$" | Select-Object -First 1
        if ($m) { return $m.Matches[0].Groups[1].Value.Trim().Trim('"') }
    }
    return $default
}
$RootPwd = Get-EnvValue 'MYSQL_ROOT_PASSWORD' 'change_me_root_password'
$DbName = Get-EnvValue 'MYSQL_DATABASE' 'omnistore_db'

function Invoke-MySql([string]$sql) {
    docker exec -e "MYSQL_PWD=$RootPwd" omnistore_mysql mysql -uroot -N -B $DbName -e $sql 2>$null
}
function Invoke-MySqlTable([string]$sql) {
    docker exec -e "MYSQL_PWD=$RootPwd" omnistore_mysql mysql -uroot $DbName -t -e $sql 2>$null | Out-String
}
function Get-NativeText([string]$cmd) { (cmd /c "$cmd 2>&1") | Out-String }

# ---------- 1. Spesifikasi mesin ----------
function Save-Specs {
    $f = Join-Path $OutRoot 'spesifikasi_mesin.txt'
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $disks = Get-CimInstance Win32_DiskDrive | ForEach-Object { "{0} ({1:N0} GB, {2})" -f $_.Model, ($_.Size / 1GB), $_.MediaType }
    $vol = Get-PSDrive -Name ((Get-Location).Drive.Name) -ErrorAction SilentlyContinue
    $lines = @()
    $lines += "=== SPESIFIKASI MESIN & LINGKUNGAN UJI ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) ==="
    $lines += "Host uji (target)  : ${HostName}:$Port"
    $lines += "Komputer           : $($cs.Manufacturer) $($cs.Model)"
    $lines += "OS                 : $($os.Caption) $($os.Version)"
    $lines += "CPU                : $($cpu.Name.Trim())"
    $lines += "Core / Thread      : $($cpu.NumberOfCores) core / $($cpu.NumberOfLogicalProcessors) logical"
    $lines += "RAM                : {0:N1} GB" -f ($cs.TotalPhysicalMemory / 1GB)
    $lines += "Disk               : " + ($disks -join '; ')
    if ($vol) { $lines += "Disk kosong drive  : {0:N1} GB" -f ($vol.Free / 1GB) }
    $lines += ""
    $lines += "--- Perangkat lunak ---"
    $lines += "Java               : " + ((Get-NativeText 'java -version') -split "`r?`n" | Select-Object -First 1)
    $jm = (Get-NativeText "`"$JMeterBat`" -v") -split "`r?`n" | Where-Object { $_ -match '\d+\.\d+\.\d+' -and $_ -notmatch 'WARN' } | Select-Object -Last 1
    $lines += "Apache JMeter      : 5.6.3 ($($jm.Trim()))"
    $lines += "JMeter heap        : $Heap"
    $lines += "Docker             : " + ((Get-NativeText 'docker --version').Trim())
    $lines += "MySQL              : " + ((Invoke-MySql 'SELECT VERSION()') -join ' ')
    $lines += "MySQL variabel     : " + ((Invoke-MySql "SELECT CONCAT('max_connections=',@@max_connections,', innodb_buffer_pool_size=',ROUND(@@innodb_buffer_pool_size/1024/1024),'MB, long_query_time=',@@long_query_time,', slow_query_log=',@@slow_query_log)") -join ' ')
    $lines += "PHP                : " + ((docker exec omnistore_backend php -r 'echo PHP_VERSION;' 2>$null) -join ' ')
    $lines += "Nginx              : " + ((docker exec omnistore_nginx nginx -v 2>&1) -join ' ')
    $lines += ""
    $lines += "--- Konfigurasi PHP-FPM (backend container) ---"
    $fpm = docker exec omnistore_backend sh -c "cat /usr/local/etc/php-fpm.d/zz-omnistore.conf" 2>$null
    $lines += $fpm
    $lines += "pm.max_children (efektif): " + ((docker exec omnistore_backend sh -c "php-fpm -tt 2>&1 | grep -i 'pm.max_children' | tail -1" 2>$null) -join ' ')
    $lines += ""
    $lines += "--- Jumlah data saat ini ---"
    $lines += (Invoke-MySqlTable "SELECT 'customers' t, COUNT(*) n FROM customers UNION ALL SELECT 'products', COUNT(*) FROM products UNION ALL SELECT 'orders', COUNT(*) FROM orders UNION ALL SELECT 'order_items', COUNT(*) FROM order_items")
    $lines | Set-Content -Path $f -Encoding UTF8
    Write-Host ($lines -join "`n")
    Write-Host "`n[OK] Spesifikasi disimpan: $f" -ForegroundColor Green
}

# ---------- 2. Statistik dari JTL ----------
function Get-Percentile([double[]]$sorted, [double]$p) {
    if ($sorted.Count -eq 0) { return 0 }
    $idx = [Math]::Min($sorted.Count - 1, [Math]::Max(0, [int][Math]::Ceiling($p / 100 * $sorted.Count) - 1))
    return $sorted[$idx]
}
function Get-JtlStats([string]$jtl, [string]$label, [int]$threads) {
    if (-not (Test-Path $jtl)) { return @() }
    $rows = Import-Csv $jtl
    if ($rows.Count -eq 0) { return @() }
    $out = @()
    $groups = @(@{ Name = 'TOTAL (tanpa Setup)'; Rows = @($rows | Where-Object { $_.label -notlike 'Setup*' }) })
    $rows | Group-Object label | ForEach-Object { $groups += @{ Name = $_.Name; Rows = @($_.Group) } }
    foreach ($g in $groups) {
        $r = $g.Rows
        if ($r.Count -eq 0) { continue }
        $el = [double[]]($r | ForEach-Object { [double]$_.elapsed }) | Sort-Object
        $ts = [double[]]($r | ForEach-Object { [double]$_.timeStamp })
        $span = (($ts | Measure-Object -Maximum).Maximum - ($ts | Measure-Object -Minimum).Minimum) / 1000.0
        $err = @($r | Where-Object { $_.success -ne 'true' }).Count
        $out += [pscustomobject]@{
            Tahap = $label; Threads = $threads; Label = $g.Name; Sampel = $r.Count
            'Throughput(req/s)' = if ($span -gt 0) { [Math]::Round($r.Count / $span, 2) } else { 0 }
            'Avg(ms)' = [Math]::Round(($el | Measure-Object -Average).Average, 1)
            'Median(ms)' = Get-Percentile $el 50
            'p95(ms)' = Get-Percentile $el 95
            'p99(ms)' = Get-Percentile $el 99
            'Max(ms)' = $el[-1]
            'Error(%)' = [Math]::Round($err / $r.Count * 100, 2)
        }
    }
    return $out
}

# ---------- 3. Satu putaran JMeter + sampling metrik ----------
function Invoke-JMeterRun([string]$label, [int]$threads, [int]$rampup, [int]$duration) {
    $dir = Join-Path $OutRoot $label
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $jtl = Join-Path $dir 'hasil.jtl'
    $dash = Join-Path $dir 'dashboard_report'
    $metrics = Join-Path $dir 'metrik_mysql.csv'
    $dstats = Join-Path $dir 'docker_stats.csv'
    $slowOut = Join-Path $dir 'slow_query_log.txt'
    'waktu,Threads_connected,Threads_running,Max_used_connections,Innodb_row_lock_waits,Innodb_row_lock_time_ms,Slow_queries,Questions' | Set-Content $metrics -Encoding UTF8
    'waktu,container,cpu,memori' | Set-Content $dstats -Encoding UTF8

    $slowBefore = [int]((docker exec omnistore_mysql sh -c "wc -l < /var/lib/mysql/mysql-slow.log" 2>$null) -join '')
    Write-Host "`n>>> [$label] threads=$threads rampup=${rampup}s durasi=${duration}s target=${HostName}:$Port" -ForegroundColor Cyan

    $argList = "-n -t `"$Plan`" -l `"$jtl`" -j `"$(Join-Path $dir 'jmeter.log')`" -e -o `"$dash`" -Jthreads=$threads -Jrampup=$rampup -Jduration=$duration -Jhost=$HostName -Jport=$Port -Jjmeter.reportgenerator.overall_granularity=5000"
    $proc = Start-Process -FilePath $JMeterBat -ArgumentList $argList -WorkingDirectory $JmeterDir -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $dir 'jmeter_stdout.txt') -RedirectStandardError (Join-Path $dir 'jmeter_stderr.txt')

    $null = $proc.Handle   # agar ExitCode terbaca setelah proses selesai
    $statusSql = "SHOW GLOBAL STATUS WHERE Variable_name IN ('Threads_connected','Threads_running','Max_used_connections','Innodb_row_lock_waits','Innodb_row_lock_time','Slow_queries','Questions')"
    $peak = @{ Threads_connected = 0; Max_used_connections = 0; Innodb_row_lock_waits = 0; Threads_running = 0 }
    while (-not $proc.HasExited) {
        $now = Get-Date -Format 'HH:mm:ss'
        $st = @{}
        Invoke-MySql $statusSql | ForEach-Object { $p = $_ -split "`t"; if ($p.Count -eq 2) { $st[$p[0]] = $p[1] } }
        if ($st.Count -gt 0) {
            "$now,$($st.Threads_connected),$($st.Threads_running),$($st.Max_used_connections),$($st.Innodb_row_lock_waits),$($st.Innodb_row_lock_time),$($st.Slow_queries),$($st.Questions)" | Add-Content $metrics
            foreach ($k in @($peak.Keys)) { if ([double]$st[$k] -gt $peak[$k]) { $peak[$k] = [double]$st[$k] } }
        }
        docker stats --no-stream --format '{{.Name}},{{.CPUPerc}},{{.MemUsage}}' 2>$null | ForEach-Object { "$now,$_" | Add-Content $dstats }
        Start-Sleep -Seconds $SampleInterval
    }
    $proc.WaitForExit()
    $proc.Refresh()

    # Slow query log (hanya yang muncul selama putaran ini)
    $segment = docker exec omnistore_mysql sh -c "tail -n +$($slowBefore + 1) /var/lib/mysql/mysql-slow.log | head -n 3000" 2>$null
    $segment | Set-Content $slowOut -Encoding UTF8
    $slowCount = @($segment | Where-Object { $_ -match '^# Query_time' }).Count

    $stats = Get-JtlStats $jtl $label $threads
    $stats | Export-Csv -Path (Join-Path $dir 'ringkasan.csv') -NoTypeInformation -Encoding UTF8
    $stats | Format-Table -AutoSize | Out-String | Write-Host
    $negStock = (Invoke-MySql 'SELECT COUNT(*) FROM products WHERE stock < 0') -join ''
    $ok = Test-Path (Join-Path $dash 'index.html')
    Write-Host ("Metrik puncak MySQL: Threads_connected={0}, Max_used_connections={1}, Innodb_row_lock_waits={2}, Slow query baru={3} | stok negatif={4} | exit JMeter={5} | dashboard={6}" -f `
            $peak.Threads_connected, $peak.Max_used_connections, $peak.Innodb_row_lock_waits, $slowCount, $negStock, $(if ($null -eq $proc.ExitCode) { 'n/a' } else { $proc.ExitCode }), $ok) -ForegroundColor Yellow

    return [pscustomobject]@{ Label = $label; Stats = $stats; Peak = $peak; SlowCount = $slowCount; Dashboard = $dash; ExitCode = $proc.ExitCode; DashOk = $ok }
}

# ---------- 4. Bersihkan query SELECT yatim pasca-tahap & Konsistensi data pasca-beban ----------
function Clear-OrphanSelectQueries {
    # Saat klien JMeter memutus koneksi karena timeout 30s, PHP-FPM & MySQL tetap melanjutkan
    # eksekusi query /api/reports/summary. Restart backend menghentikan backlog PHP-FPM, lalu
    # KILL query SELECT milik omnistore_app memastikan tahap uji berikutnya mulai dari kondisi bersih.
    docker restart omnistore_backend 2>$null | Out-Null
    $ids = Invoke-MySql "SELECT ID FROM information_schema.PROCESSLIST WHERE USER='omnistore_app' AND COMMAND IN ('Query','Execute') AND LOWER(COALESCE(INFO,'')) LIKE 'select%'"
    if ($ids) {
        $killSql = ($ids | Where-Object { $_ -match '^\d+$' } | ForEach-Object { "KILL $_;" }) -join ' '
        if ($killSql) { Invoke-MySql $killSql | Out-Null }
    }
    for ($i = 0; $i -lt 15; $i++) {
        if (Test-ApiReady) { break }
        Start-Sleep -Seconds 1
    }
}

function Test-Consistency {
    Write-Host "`n=== CEK KONSISTENSI DATA PASCA-BEBAN ===" -ForegroundColor Cyan
    $neg = [int]((Invoke-MySql 'SELECT COUNT(*) FROM products WHERE stock < 0') -join '')
    $mismatch = [int]((Invoke-MySql "SELECT COUNT(*) FROM (SELECT o.order_id FROM orders o LEFT JOIN order_items oi ON oi.order_id = o.order_id GROUP BY o.order_id, o.total_amount HAVING ABS(o.total_amount - COALESCE(SUM(oi.net_sales),0)) > 0.01) t") -join '')
    $orphItems = [int]((Invoke-MySql 'SELECT COUNT(*) FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id WHERE o.order_id IS NULL') -join '')
    $orphProd = [int]((Invoke-MySql 'SELECT COUNT(*) FROM order_items oi LEFT JOIN products p ON p.product_id = oi.product_id WHERE p.product_id IS NULL') -join '')
    $counts = Invoke-MySqlTable "SELECT 'orders' t, COUNT(*) n FROM orders UNION ALL SELECT 'order_items', COUNT(*) FROM order_items UNION ALL SELECT 'products', COUNT(*) FROM products"
    $res = @(
        "Waktu cek                                           : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
        "SELECT COUNT(*) FROM products WHERE stock < 0       : $neg   (harus 0)  -> $(if ($neg -eq 0) {'LULUS'} else {'GAGAL'})",
        "Order dgn total_amount != SUM(order_items.net_sales): $mismatch   (harus 0)  -> $(if ($mismatch -eq 0) {'LULUS'} else {'GAGAL'})",
        "order_items tanpa order induk (orphan)              : $orphItems   (harus 0)  -> $(if ($orphItems -eq 0) {'LULUS'} else {'GAGAL'})",
        "order_items tanpa produk (orphan)                   : $orphProd   (harus 0)  -> $(if ($orphProd -eq 0) {'LULUS'} else {'GAGAL'})",
        "", $counts
    )
    $res | ForEach-Object { Write-Host $_ }
    $res | Set-Content (Join-Path $OutRoot 'konsistensi_data.txt') -Encoding UTF8
    return ($neg -eq 0 -and $mismatch -eq 0 -and $orphItems -eq 0 -and $orphProd -eq 0)
}

# ---------- Pre-flight ----------
function Test-ApiReady {
    try { $r = Invoke-RestMethod -Uri "http://${HostName}:$Port/api/health" -TimeoutSec 8; return ($r.status -eq 'ok') } catch { return $false }
}

Write-Host "OmniStore JMeter Runner | mode=$Mode | hasil -> $OutRoot" -ForegroundColor Green
Save-Specs
if ($Mode -eq 'info') { exit 0 }
if ($Mode -eq 'consistency') { $ok = Test-Consistency; exit ([int](-not $ok)) }

if (-not (Test-ApiReady)) { Write-Error "API http://${HostName}:$Port/api/health tidak merespons OK. Jalankan: docker compose up -d"; exit 1 }
Invoke-MySql "SET GLOBAL slow_query_log = 'ON'" | Out-Null

$runs = @()
switch ($Mode) {
    'smoke' { $runs += Invoke-JMeterRun 'smoke' $Threads $RampUp $Duration }
    'custom' { $runs += Invoke-JMeterRun "custom_${Threads}thr" $Threads $RampUp $Duration }
    'load' {
        $runs += Invoke-JMeterRun "load_${LoadThreads}thr" $LoadThreads ([Math]::Min(20, $LoadThreads)) $LoadDuration
        Clear-OrphanSelectQueries
    }
    'stress' {
        foreach ($t in $Steps) {
            $ramp = [int][Math]::Min(30, [Math]::Max(5, $t / 4))
            $runs += Invoke-JMeterRun ("step_{0:D3}thr" -f $t) $t $ramp $StepDuration
            Clear-OrphanSelectQueries
            if ($t -ne $Steps[-1]) { Write-Host "Cooldown $CooldownSec detik..."; Start-Sleep -Seconds $CooldownSec }
        }
    }
}

# ---------- Ringkasan gabungan ----------
$all = @(); foreach ($r in $runs) { $all += $r.Stats }
$total = @($all | Where-Object { $_.Label -like 'TOTAL*' })
if ($total.Count -gt 0) {
    $total | Export-Csv (Join-Path $OutRoot 'ringkasan_semua_tahap.csv') -NoTypeInformation -Encoding UTF8
    Write-Host "`n=== RINGKASAN SEMUA TAHAP (TOTAL) ===" -ForegroundColor Cyan
    $total | Format-Table Tahap, Threads, Sampel, 'Throughput(req/s)', 'Avg(ms)', 'Median(ms)', 'p95(ms)', 'p99(ms)', 'Error(%)' -AutoSize | Out-String | Write-Host
    $pass = @($total | Where-Object { $_.'p95(ms)' -lt 2000 -and $_.'Error(%)' -lt 1 })
    if ($pass.Count -gt 0) {
        $best = ($pass | Measure-Object Threads -Maximum).Maximum
        Write-Host "Kriteria lulus (p95 < 2000 ms DAN error < 1%): thread maksimum yang lolos = $best" -ForegroundColor Green
    }
    else { Write-Host 'Tidak ada tahap yang memenuhi kriteria p95 < 2000 ms dan error < 1%.' -ForegroundColor Red }
}
$consistent = Test-Consistency
Write-Host "`nSemua artefak: $OutRoot" -ForegroundColor Green
$bad = @($runs | Where-Object { -not $_.DashOk }).Count
if ($bad -gt 0 -or -not $consistent) { exit 2 }
exit 0
