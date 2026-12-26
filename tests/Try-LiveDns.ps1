# Try-LiveDns.ps1
# Sends real DNS queries with net-boost's own packet code. Not part of the
# test suite, because it needs the internet. Usage:
#   pwsh -File tests/Try-LiveDns.ps1
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'src/Platform.ps1')
. (Join-Path $root 'src/Dns.ps1')
. (Join-Path $root 'src/Measure.ps1')
foreach ($s in '1.1.1.1', '8.8.8.8', '9.9.9.9', '208.67.222.222') {
    $a = Send-NbDnsQuery -Server $s -Name 'example.com'
    $b = Send-NbDnsQuery -Server $s -Name (New-NbRandomName)
    Write-Host ('{0,-16} example.com: ok={1} {2} ms rcode={3}   made-up name: ok={4} {5} ms rcode={6}' -f $s, $a.Ok, $a.Ms, $a.Rcode, $b.Ok, $b.Ms, $b.Rcode)
}
$servers = @($script:NbProviders | ForEach-Object { [pscustomobject]@{ Label = $_.Name; Address = $_.V4[0]; Provider = $_.Name; IsCurrent = $false; Rank = 99; Family = 'IPv4' } })
Measure-NbResolvers -Servers $servers -UncachedCount 4 | Format-Table Label, Score, CachedMs, UncachedMs, FailPercent
