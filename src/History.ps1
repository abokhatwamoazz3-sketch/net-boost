# History.ps1
# Saved speed tests, so "after" can be compared with "before".

function Get-NbTestsPath { return (Join-Path (Get-NbDataDir) 'tests.json') }

function Read-NbTests {
    $p = Get-NbTestsPath
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    $raw = Get-Content -LiteralPath $p -Raw
    if (-not $raw -or -not $raw.Trim()) { return @() }
    foreach ($x in (ConvertFrom-Json $raw)) { $x }
}

function Add-NbTest {
    param([Parameter(Mandatory)]$Test)
    $all = @(Read-NbTests) + $Test
    $dir = Get-NbDataDir
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Set-Content -LiteralPath (Get-NbTestsPath) -Value (ConvertTo-Json -InputObject @($all) -Depth 5) -Encoding UTF8
}

function Get-NbBufferbloat {
    # How much latency rises while the line is busy. Grades follow the usual
    # rule of thumb: under 30 ms extra is fine, over 100 ms is felt in calls and games.
    param($Test)
    if (-not $Test -or $null -eq $Test.IdleMs -or $null -eq $Test.LoadedMs) { return $null }
    $extra = [math]::Round([double]$Test.LoadedMs - [double]$Test.IdleMs)
    $grade = 'Good'
    if ($extra -ge 100) { $grade = 'Bad' } elseif ($extra -ge 30) { $grade = 'Some' }
    return [pscustomobject]@{ ExtraMs = $extra; Grade = $grade }
}

function Invoke-NbSpeedTest {
    # Latency to the router and to the internet, jitter, loss, download speed,
    # latency while downloading, and how long a fresh DNS lookup takes.
    param([string]$Label = '', $Facts)
    $gw = Get-NbGateway
    $router = $null
    if ($gw) { $router = Get-NbPingStats (Invoke-NbPing -Target $gw -Count 15) }
    $idle = Get-NbPingStats (Invoke-NbPing -Target '1.1.1.1' -Count 20)
    $load = $null
    $loaded = $null
    $note = ''
    try {
        $load = Invoke-NbLoadTest -PingTarget '1.1.1.1' -Seconds 8
        $loaded = Get-NbPingStats $load
    } catch {
        $note = 'The download test could not reach speed.cloudflare.com: ' + $_.Exception.Message
    }
    $dnsServer = $null
    if ($Facts -and $Facts.Active.Count -and @($Facts.Active[0].DnsV4).Count) { $dnsServer = $Facts.Active[0].DnsV4[0] }
    $dnsMs = $null
    if ($dnsServer) {
        $times = @()
        for ($i = 0; $i -lt 6; $i++) {
            $r = Send-NbDnsQuery -Server $dnsServer -Name (New-NbRandomName -Parent $script:NbUncachedParents[$i % $script:NbUncachedParents.Count])
            if ($r.Ok) { $times += [double]$r.Ms }
        }
        if ($times.Count) { $dnsMs = [math]::Round((Get-NbMedian $times), 1) }
    }
    return [pscustomobject]@{
        Time = (Get-NbNow).ToString('s'); Label = $Label
        RouterMs = $(if ($router) { $router.Median } else { $null })
        IdleMs = $idle.Median; JitterMs = $idle.Jitter; LossPercent = $idle.LossPercent
        DownMbps = $(if ($load) { $load.Mbps } else { $null }); LoadedMs = $(if ($loaded) { $loaded.Median } else { $null })
        DnsServer = $dnsServer; DnsMs = $dnsMs; Note = $note
    }
}
