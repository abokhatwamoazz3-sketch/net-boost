# delivery-optimization: stops uploading Windows updates to strangers' PCs.

Register-NbCheck @{
    Id = 'delivery-optimization'
    Name = 'Stop uploading Windows updates to PCs on the internet'
    Impact = 'Small'
    Why = 'With "Devices on the Internet" on, Windows uploads parts of updates to other people''s PCs. Windows limits it, but on a slow upload line (common with cable and DSL) it takes upload bandwidth that video calls, games and your own uploads need, and a full upload raises the delay of everything else. "Local network" still shares between your own PCs.'
    Tradeoff = 'Your PC stops helping strangers download updates. Your own PCs still share with each other.'
    Test = {
        param($f)
        $d = $f.DeliveryOptimization
        if (-not $d -or -not $d.Mode) { return New-NbResult -Status NotApplicable -Summary 'Delivery Optimization settings could not be read.' }
        if ($d.Mode -ne 'Internet') {
            $plain = 'off'
            if ($d.Mode -eq 'Lan') { $plain = 'your local network only' } elseif ($d.Mode -eq 'Group') { $plain = 'a group your organization set' }
            return New-NbResult -Status Ok -Summary ('Update sharing is set to {0}, so nothing is uploaded to strangers.' -f $plain)
        }
        if ($d.Provider -match 'Group Policy|Mdm|Policy') { return New-NbResult -Status Advice -Summary 'Update sharing with the internet is set by your organization''s policy, so it is left alone.' }
        return New-NbResult -Status Optional -Summary 'Windows shares updates with PCs on the internet. Limiting it to your local network frees upload bandwidth.'
    }
    Apply = {
        param($f, $selected)
        $prev = [string]$f.DeliveryOptimization.Mode
        if ($prev -ne 'Internet') { return $null }
        Set-NbDeliveryOptimization -Mode 'Lan'
        return [pscustomobject]@{ Previous = $prev }
    }
    Undo = {
        param($d)
        Set-NbDeliveryOptimization -Mode ([string]$d.Previous)
    }
}
