# Dns.ps1
# Builds DNS query packets and reads DNS answers (RFC 1035). Plain .NET, no
# Windows calls, so the tests run it anywhere.

$script:NbDnsTypes = @{ A = 1; AAAA = 28 }

function New-NbDnsQuery {
    # One question, "recursion desired" set.
    param([Parameter(Mandatory)][int]$Id, [Parameter(Mandatory)][string]$Name, [string]$Type = 'A')
    $bytes = New-Object System.Collections.Generic.List[byte]
    $bytes.Add([byte](($Id -shr 8) -band 0xFF)); $bytes.Add([byte]($Id -band 0xFF))
    $bytes.Add(0x01); $bytes.Add(0x00)                         # flags: RD
    $bytes.Add(0x00); $bytes.Add(0x01)                         # QDCOUNT 1
    for ($i = 0; $i -lt 6; $i++) { $bytes.Add(0x00) }          # AN, NS, AR = 0
    foreach ($label in $Name.TrimEnd('.').Split('.')) {
        $l = [Text.Encoding]::ASCII.GetBytes($label)
        if ($l.Length -eq 0 -or $l.Length -gt 63) { throw "Bad DNS name '$Name'." }
        $bytes.Add([byte]$l.Length)
        foreach ($b in $l) { $bytes.Add($b) }
    }
    $bytes.Add(0x00)
    $t = $script:NbDnsTypes[$Type]
    $bytes.Add([byte](($t -shr 8) -band 0xFF)); $bytes.Add([byte]($t -band 0xFF))
    $bytes.Add(0x00); $bytes.Add(0x01)                         # class IN
    return , $bytes.ToArray()
}

function Read-NbDnsName {
    # Reads a (possibly compressed) name at $Offset. Returns the name and
    # where the name ends in the packet.
    param([byte[]]$Bytes, [int]$Offset)
    $labels = @()
    $pos = $Offset
    $end = -1
    $jumps = 0
    while ($true) {
        if ($pos -ge $Bytes.Length) { throw 'DNS name runs past the end of the packet.' }
        $len = [int]$Bytes[$pos]
        if ($len -eq 0) { $pos++; break }
        if (($len -band 0xC0) -eq 0xC0) {
            if ($pos + 1 -ge $Bytes.Length) { throw 'Broken DNS pointer.' }
            if ($end -lt 0) { $end = $pos + 2 }
            $pos = (($len -band 0x3F) -shl 8) -bor [int]$Bytes[$pos + 1]
            $jumps++
            if ($jumps -gt 20) { throw 'DNS pointer loop.' }
            continue
        }
        if ($pos + 1 + $len -gt $Bytes.Length) { throw 'DNS label runs past the end of the packet.' }
        $labels += [Text.Encoding]::ASCII.GetString($Bytes, $pos + 1, $len)
        $pos += 1 + $len
    }
    if ($end -lt 0) { $end = $pos }
    return [pscustomobject]@{ Name = ($labels -join '.'); Next = $end }
}

function ConvertFrom-NbDnsResponse {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    if ($Bytes.Length -lt 12) { throw 'DNS answer too short.' }
    $id = ([int]$Bytes[0] -shl 8) -bor [int]$Bytes[1]
    $flags = ([int]$Bytes[2] -shl 8) -bor [int]$Bytes[3]
    $qd = ([int]$Bytes[4] -shl 8) -bor [int]$Bytes[5]
    $an = ([int]$Bytes[6] -shl 8) -bor [int]$Bytes[7]
    $pos = 12
    for ($i = 0; $i -lt $qd; $i++) { $pos = (Read-NbDnsName -Bytes $Bytes -Offset $pos).Next + 4 }
    $answers = @()
    for ($i = 0; $i -lt $an; $i++) {
        $n = Read-NbDnsName -Bytes $Bytes -Offset $pos
        $pos = $n.Next
        $type = ([int]$Bytes[$pos] -shl 8) -bor [int]$Bytes[$pos + 1]
        $rdlen = ([int]$Bytes[$pos + 8] -shl 8) -bor [int]$Bytes[$pos + 9]
        $rd = $pos + 10
        if ($rd + $rdlen -gt $Bytes.Length) { throw 'DNS record runs past the end of the packet.' }
        if ($type -eq 1 -and $rdlen -eq 4) { $answers += ('{0}.{1}.{2}.{3}' -f $Bytes[$rd], $Bytes[$rd + 1], $Bytes[$rd + 2], $Bytes[$rd + 3]) }
        elseif ($type -eq 28 -and $rdlen -eq 16) {
            $b = New-Object byte[] 16
            [Array]::Copy($Bytes, $rd, $b, 0, 16)
            $answers += ([System.Net.IPAddress]::new($b)).ToString()
        }
        $pos = $rd + $rdlen
    }
    return [pscustomobject]@{
        Id = $id
        IsResponse = (($flags -band 0x8000) -ne 0)
        Rcode = ($flags -band 0x000F)
        Truncated = (($flags -band 0x0200) -ne 0)
        AnswerCount = $an
        Addresses = $answers
    }
}

function New-NbRandomName {
    # A name nobody has asked for, so the server has to look it up for real
    # (an "uncached" lookup). The parent domains are big, unsigned zones.
    param([string]$Parent = 'google.com')
    $chars = 'abcdefghijklmnopqrstuvwxyz0123456789'.ToCharArray()
    $label = 'nb' + (-join (1..10 | ForEach-Object { $chars[(Get-Random -Maximum $chars.Length)] }))
    return $label + '.' + $Parent
}
