function Get-WindowsRolloutRootCertificates {
    $bestaetigt = @{}
    $gesperrt = @{}
    foreach ($bereich in @('CurrentUser','LocalMachine')) {
        foreach ($speicher in @('Root','Disallowed')) {
            $store = New-Object Security.Cryptography.X509Certificates.X509Store($speicher, $bereich)
            try {
                # An optional Disallowed store may not have been created on this machine.
                if ($speicher -eq 'Disallowed' -and -not (Test-Path "Cert:\$bereich\Disallowed")) { continue }
                $store.Open('ReadOnly, OpenExistingOnly')
                foreach ($cert in $store.Certificates) {
                    if ($speicher -eq 'Root') { $bestaetigt[$cert.Thumbprint] = $cert.RawData }
                    else { $gesperrt[$cert.Thumbprint] = $true }
                }
            } finally { $store.Close() }
        }
    }
    foreach ($thumbprint in $bestaetigt.Keys) {
        if (-not $gesperrt.ContainsKey($thumbprint)) {
            '-----BEGIN CERTIFICATE-----'
            [Convert]::ToBase64String($bestaetigt[$thumbprint], 'InsertLineBreaks')
            '-----END CERTIFICATE-----'
        }
    }
}

function Initialize-DockerRolloutTls([string]$Container, [string]$TlsCa) {
    $ziel = '/tmp/charwali-ca.pem'
    if ($TlsCa) {
        Send-RolloutFile (Resolve-Path -LiteralPath $TlsCa).Path $Container $ziel
    } else {
        $pfad = Invoke-RolloutDocker -Argumente @('exec',$Container,'sh','-ec',
            'for p in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/cert.pem /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem; do if test -r $p && test -s $p && grep -q BEGIN.CERTIFICATE $p; then printf ''%s\n'' $p; exit; fi; done')
        if ($pfad) { return $pfad }

        if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
            $pem = @(Get-WindowsRolloutRootCertificates)
            if (-not $pem.Count) { throw 'Der Windows-Stammzertifikatsspeicher enthaelt keine vertrauenswuerdigen Zertifikate.' }
            Invoke-RolloutDocker -Argumente @('exec','-i',$Container,'sh','-ec',
                'umask 077; cat > /tmp/charwali-ca.pem') -Eingabe ($pem -join "`n")
        } else {
            $hostCa = @('/etc/ssl/certs/ca-certificates.crt','/etc/pki/tls/certs/ca-bundle.crt','/etc/ssl/cert.pem',
                '/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem') | Where-Object {
                (Test-Path -LiteralPath $_ -PathType Leaf) -and (Get-Item -LiteralPath $_).Length -gt 0
            } | Select-Object -First 1
            if (-not $hostCa) { throw 'Kein vertrauenswuerdiges CA-Bundle gefunden. -TlsCa mit einer vertrauenswuerdigen PEM-Datei angeben.' }
            Send-RolloutFile $hostCa $Container $ziel
        }
    }
    Invoke-RolloutDocker -Argumente @('exec',$Container,'sh','-ec',
        'test -r /tmp/charwali-ca.pem && test -s /tmp/charwali-ca.pem && grep -q BEGIN.CERTIFICATE /tmp/charwali-ca.pem')
    return $ziel
}
