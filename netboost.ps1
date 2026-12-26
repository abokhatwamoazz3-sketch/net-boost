<#
.SYNOPSIS
  net-boost: measures your connection and makes the changes on this PC that
  really make it faster: the fastest DNS server for where you are, TCP
  auto-tuning back on, no update uploads to strangers, and more. Every change
  can be undone.

.EXAMPLE
  .\netboost.ps1                   # menu
  .\netboost.ps1 test -Label before
  .\netboost.ps1 scan              # measure and explain (changes nothing)
  .\netboost.ps1 fix               # choose what to change
  .\netboost.ps1 fix -Yes          # apply everything Recommended
  .\netboost.ps1 test -Label after # compare with the first test
  .\netboost.ps1 undo              # put changes back
  .\netboost.ps1 history           # every saved test
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('menu', 'scan', 'fix', 'undo', 'test', 'history', 'help')][string]$Command = 'menu',
    [string[]]$Only,
    [switch]$Yes,
    [switch]$IncludeOptional,
    [switch]$All,
    [string]$Label = '',
    [switch]$NoElevate,
    [switch]$PauseAtEnd,
    [string]$DataDir
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'src\Platform.ps1')
. (Join-Path $PSScriptRoot 'src\Dns.ps1')
. (Join-Path $PSScriptRoot 'src\Measure.ps1')
. (Join-Path $PSScriptRoot 'src\History.ps1')
. (Join-Path $PSScriptRoot 'src\Scan.ps1')
. (Join-Path $PSScriptRoot 'src\Core.ps1')
. (Join-Path $PSScriptRoot 'src\Ui.ps1')
foreach ($checkFile in Get-NbCheckFiles (Join-Path $PSScriptRoot 'checks')) { . $checkFile }
if ($DataDir) { $script:NbDataDir = $DataDir }

if ($Command -eq 'help') { Get-Help $PSCommandPath -Detailed; return }

# Changing DNS, TCP and adapter settings needs administrator rights. Measuring does not.
$needsAdmin = 'menu', 'fix', 'undo'
if ($needsAdmin -contains $Command -and -not $NoElevate -and -not (Test-NbAdmin)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), $Command, '-PauseAtEnd')
    foreach ($p in 'Yes', 'IncludeOptional', 'All') { if ((Get-Variable $p -ValueOnly)) { $argList += "-$p" } }
    if ($Only) { $argList += '-Only'; $argList += ($Only -join ',') }
    if ($DataDir) { $argList += '-DataDir'; $argList += ('"{0}"' -f $DataDir) }
    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList | Out-Null
        Write-Host 'Continuing in the administrator window.'
        return
    } catch {
        Write-Host 'Administrator rights were not given; net-boost can measure but not change settings.' -ForegroundColor Yellow
    }
}

$logDir = Join-Path (Get-NbDataDir) 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
try { Start-Transcript -Path (Join-Path $logDir ((Get-Date).ToString('yyyyMMdd-HHmmss') + "-$Command.log")) | Out-Null } catch { }

try {
    function Get-FactsOnce {
        if (-not $script:factsCache) { Write-Host 'Measuring DNS servers (about 20 seconds)...' -ForegroundColor DarkGray; $script:factsCache = Get-NbFacts }
        return $script:factsCache
    }
    function Show-Scan { $f = Get-FactsOnce; Show-NbFacts $f; [void](Show-NbScan -Results (Invoke-NbChecks -Facts $f -Only $Only)) }
    function Invoke-Test {
        param([string]$TestLabel)
        Write-Host 'Testing for about 20 seconds (pings, an 8 second download from Cloudflare, DNS lookups)...' -ForegroundColor DarkGray
        $earlier = @(Read-NbTests)
        $t = Invoke-NbSpeedTest -Label $TestLabel -Facts (Get-NbFacts -SkipBench)
        Add-NbTest -Test $t
        Show-NbTest -Test $t -Earlier $earlier
    }
    switch ($Command) {
        'scan' { Show-Scan; Write-NbLine ''; Write-NbLine 'Nothing was changed. Run "fix" to choose what to change.' Cyan }
        'fix' { [void](Invoke-NbFixCommand -Facts (Get-FactsOnce) -Yes:$Yes -IncludeOptional:$IncludeOptional -Only $Only) }
        'undo' { [void](Invoke-NbUndoCommand -All:$All -Yes:$Yes) }
        'test' { Invoke-Test -TestLabel $Label }
        'history' { Show-NbHistory }
        'menu' {
            while ($true) {
                Write-NbLine ''
                Write-NbLine 'net-boost' Cyan
                Write-NbLine '  1. Test: measure speed and delay (saved, to compare later)'
                Write-NbLine '  2. Scan: what could be faster (changes nothing)'
                Write-NbLine '  3. Fix: choose what to change'
                Write-NbLine '  4. Undo: put changes back'
                Write-NbLine '  5. History: every saved test'
                Write-NbLine '  Q. Quit'
                $c = Read-Host 'Choose'
                switch -Regex ($c) {
                    '^\s*1' { Invoke-Test -TestLabel '' }
                    '^\s*2' { Show-Scan }
                    '^\s*3' { [void](Invoke-NbFixCommand -Facts (Get-FactsOnce)); $script:factsCache = $null }
                    '^\s*4' { [void](Invoke-NbUndoCommand); $script:factsCache = $null }
                    '^\s*5' { Show-NbHistory }
                    '^\s*[qQ]' { return }
                }
            }
        }
    }
} finally {
    try { Stop-Transcript | Out-Null } catch { }
    if ($PauseAtEnd) { Read-Host 'Press Enter to close' | Out-Null }
}
