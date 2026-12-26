# adapter-power-saving: stops Windows turning the network adapter off.

Register-NbCheck @{
    Id = 'adapter-power-saving'
    Name = 'Keep the network adapter powered'
    Impact = 'Small'
    Kind = 'Change'
    ResetsAdapter = $true
    Why = 'With "Allow the computer to turn off this device to save power" on, Windows may power the adapter down. Some adapters then reconnect slowly or drop the connection after sleep. On many PCs it changes nothing, so it is optional.'
    Tradeoff = 'A little more battery use on laptops.'
    Test = {
        param($f)
        $on = @($f.Adapters | Where-Object { -not $_.Virtual -and -not $_.IsVpn -and ($_.Kind -eq 'WiFi' -or $_.Kind -eq 'Ethernet') -and $_.PowerSaving -eq 'Enabled' })
        $known = @($f.Adapters | Where-Object { -not $_.Virtual -and ($_.Kind -eq 'WiFi' -or $_.Kind -eq 'Ethernet') -and $_.PowerSaving })
        if ($known.Count -eq 0) { return New-NbResult -Status NotApplicable -Summary 'No adapter with this setting.' }
        if ($on.Count -eq 0) { return New-NbResult -Status Ok -Summary 'Windows is not allowed to turn your network adapters off.' }
        $items = @($on | ForEach-Object { New-NbItem -Key $_.Alias -Label $_.Alias -Detail $_.Description -Suggested $true -Data $_.Alias })
        return New-NbResult -Status Optional -Summary ('Windows may turn off {0} to save power.' -f (($on | ForEach-Object { $_.Alias }) -join ' and ')) -Items $items
    }
    Apply = {
        param($f, $selected)
        $done = @()
        foreach ($i in @($selected)) {
            Set-NbAdapterPowerSaving -Adapter ([string]$i.Data) -Value 'Disabled'
            $done += [string]$i.Data
        }
        if ($done.Count -eq 0) { return $null }
        return [pscustomobject]@{ Adapters = $done }
    }
    Undo = {
        param($d)
        foreach ($a in @($d.Adapters)) { Set-NbAdapterPowerSaving -Adapter ([string]$a) -Value 'Enabled' }
    }
}
