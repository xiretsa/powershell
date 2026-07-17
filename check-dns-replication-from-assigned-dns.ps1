param(
    [Parameter(Mandatory = $true)]
    [string]$Domain,

    [ValidateSet("A","AAAA","CNAME","MX","NS","SOA","TXT","SRV","PTR","ANY")]
    [string]$RecordType = "A"
)

function Format-DnsRecord {
    param([Parameter(Mandatory = $true)]$Record)

    switch ($Record.Type) {
        "A"     { return $Record.IPAddress }
        "AAAA"  { return $Record.IPAddress }
        "CNAME" { return $Record.NameHost }
        "NS"    { return $Record.NameHost }
        "MX"    { return "{0} (Pref={1})" -f $Record.NameExchange, $Record.Preference }
        "SOA"   { return "{0} / Serial={1}" -f $Record.PrimaryServer, $Record.SerialNumber }
        "TXT"   { return ($Record.Strings -join "") }
        "SRV"   { return "{0}:{1} (Prio={2},Weight={3})" -f $Record.NameTarget, $Record.Port, $Record.Priority, $Record.Weight }
        default { return ($Record | ConvertTo-Json -Compress -Depth 4) }
    }
}

$dnsServers = Get-DnsClientServerAddress -AddressFamily IPv4,IPv6 |
    Where-Object { $_.ServerAddresses -and $_.ServerAddresses.Count -gt 0 } |
    Select-Object -ExpandProperty ServerAddresses |
    Sort-Object -Unique

if (-not $dnsServers) {
    Write-Error "Aucun serveur DNS configuré sur ce PC."
    exit 1
}

$results = foreach ($server in $dnsServers) {
    try {
        $response = Resolve-DnsName -Name $Domain -Type $RecordType -Server $server -DnsOnly -NoHostsFile -ErrorAction Stop

        $records = $response | Where-Object { $_.Type -eq $RecordType -or $RecordType -eq "ANY" }
        $answer = ($records | ForEach-Object { Format-DnsRecord $_ } | Sort-Object -Unique) -join " ; "
        if ([string]::IsNullOrWhiteSpace($answer)) { $answer = "(Aucune donnée exploitable)" }

        [PSCustomObject]@{
            Server  = $server
            Success = $true
            Answer  = $answer
            Error   = $null
        }
    }
    catch {
        [PSCustomObject]@{
            Server  = $server
            Success = $false
            Answer  = $null
            Error   = $_.Exception.Message
        }
    }
}

$results | Sort-Object Server | Format-Table -AutoSize

$ok = $results | Where-Object { $_.Success }
$distinctAnswers = $ok | Select-Object -ExpandProperty Answer -Unique

Write-Host ""
if ($ok.Count -eq 0) {
    Write-Host "Aucune réponse DNS valide reçue." -ForegroundColor Red
}
elseif ($distinctAnswers.Count -eq 1) {
    Write-Host "OK: Les serveurs DNS retournent la même réponse (réplication cohérente)." -ForegroundColor Green
}
else {
    Write-Host "ATTENTION: Les serveurs DNS ne retournent pas tous la même réponse (réplication possiblement incomplète)." -ForegroundColor Yellow
}
