<#
.SYNOPSIS
  OEC129 Kubernetes for Administrators (CKA) - corso in 4 giorni.
  Installa Multipass con winget, crea la rete del laboratorio a indirizzi fissi
  e le macchine Ubuntu del cluster, SENZA Kubernetes.
  Equivale all'esercizio 2.1 del workbook del Giorno 1.

.DESCRIPTION
  Da eseguire sulla postazione Windows 11, in PowerShell come amministratore:

    powershell -ExecutionPolicy Bypass -File .\crea-macchine.ps1

  Macchine del Giorno 5 (alta affidabilita'):

    powershell -ExecutionPolicy Bypass -File .\crea-macchine.ps1 -Nodi k8s-cp2,k8s-cp3,k8s-lb

  Lo script si puo' rilanciare: salta cio' che esiste gia'.
  Al termine ogni macchina ha uno snapshot 'iniziale'.

.PARAMETER Nodi
  Macchine da creare. Predefinito: k8s-cp, k8s-w1, k8s-w2.
.PARAMETER SenzaSnapshot
  Non prende lo snapshot finale.
#>
param(
    [string[]]$Nodi = @('k8s-cp', 'k8s-w1', 'k8s-w2'),
    [switch]$SenzaSnapshot
)
$K8s           = ''
$Snapshot      = 'iniziale'
$NomeCloudInit = 'nodo.yaml'
$TimeoutLancio = 900
$ControlloNodo = ''
$Prossimo      = "Macchine pronte. Entra in un nodo con: multipass shell k8s-cp`nProsegui con l'esercizio 2.2 del workbook."

# ---------------------------------------------------------------------------
# Parametri e controlli iniziali
# ---------------------------------------------------------------------------
$ErrorActionPreference = 'Stop'
$Cartella   = 'C:\k8s-lab'
$Switch     = 'k8s-lab'
$IpHost     = '172.16.90.1'
$Immagine   = '24.04'
$Log        = Join-Path $Cartella 'crea-macchine.log'

# nome -> numero finale dell'indirizzo, CPU, memoria
$Profili = @{
    'k8s-cp'  = @{ N = 10; Cpu = 2; Mem = '3G' }
    'k8s-w1'  = @{ N = 11; Cpu = 2; Mem = '2G' }
    'k8s-w2'  = @{ N = 12; Cpu = 2; Mem = '2G' }
    'k8s-cp2' = @{ N = 13; Cpu = 2; Mem = '2G' }
    'k8s-cp3' = @{ N = 14; Cpu = 2; Mem = '2G' }
    'k8s-lb'  = @{ N = 15; Cpu = 1; Mem = '1G' }
}

New-Item -ItemType Directory -Force $Cartella | Out-Null

function Scrivi([string]$Testo, [string]$Colore = 'Gray') {
    $riga = '{0:HH:mm:ss}  {1}' -f (Get-Date), $Testo
    Write-Host $riga -ForegroundColor $Colore
    Add-Content -Path $Log -Value $riga
}
function Ferma([string]$Testo) {
    Scrivi "ERRORE: $Testo" 'Red'
    exit 1
}

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Ferma 'avvia PowerShell come amministratore.' }

$Nodi = @($Nodi | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
foreach ($n in $Nodi) {
    if (-not $Profili.ContainsKey($n)) { Ferma "nodo sconosciuto: $n. Nodi ammessi: $($Profili.Keys -join ', ')" }
}

# ---------------------------------------------------------------------------
# Multipass: esecuzione con standard input chiuso e tempo massimo
# ---------------------------------------------------------------------------
$mp = 'C:\Program Files\Multipass\bin\multipass.exe'

function Avvia-Multipass([string]$Argomenti, [int]$SecondiMax = 900) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = $mp
    $psi.Arguments              = $Argomenti
    $psi.UseShellExecute        = $false
    $psi.CreateNoWindow         = $true
    $psi.RedirectStandardInput  = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.StandardInput.Close()
    $tOut = $p.StandardOutput.ReadToEndAsync()
    $tErr = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($SecondiMax * 1000)) {
        try { $p.Kill() } catch { }
        return @{ Uscita = -1; Testo = "TIMEOUT dopo $SecondiMax secondi" }
    }
    return @{ Uscita = $p.ExitCode; Testo = ($tOut.Result + $tErr.Result).Trim() }
}

# Esegue un comando bash sul nodo, trasferito in base64
function Sul-Nodo([string]$Nodo, [string]$Comando, [int]$SecondiMax = 300) {
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Comando.Replace("`r`n", "`n")))
    return Avvia-Multipass "exec $Nodo -- bash -c `"echo $b64 | base64 -d | sudo bash`"" $SecondiMax
}

# ---------------------------------------------------------------------------
# 1. Postazione: Hyper-V, WSL, memoria
# ---------------------------------------------------------------------------
Scrivi '1. Controllo della postazione' 'Cyan'
if (-not (Get-Command New-VMSwitch -ErrorAction SilentlyContinue)) { Ferma 'manca il modulo PowerShell di Hyper-V (strumenti di gestione di Hyper-V).' }
$vmms = Get-Service vmms -ErrorAction SilentlyContinue
if (-not $vmms -or $vmms.Status -ne 'Running') { Ferma 'Hyper-V non attivo (servizio vmms assente o fermo).' }
try { & wsl.exe --shutdown 2>&1 | Out-Null } catch { }
$liberaGB = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)
$serveGB  = ($Nodi | ForEach-Object { [int]($Profili[$_].Mem -replace 'G','') } | Measure-Object -Sum).Sum
Scrivi "   memoria libera $liberaGB GB, richiesta dai nodi $serveGB GB"
if ($liberaGB -lt $serveGB + 1) { Scrivi '   ATTENZIONE: memoria scarsa, chiudi i programmi aperti.' 'Yellow' }

# ---------------------------------------------------------------------------
# 2. Multipass con winget
# ---------------------------------------------------------------------------
Scrivi '2. Multipass' 'Cyan'
if (-not (Test-Path $mp)) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Ferma 'winget non disponibile su questa postazione.' }
    Scrivi '   installazione con winget...'
    & winget install --id Canonical.Multipass --exact --silent --accept-package-agreements --accept-source-agreements | Out-Null
    if (-not (Test-Path $mp)) { Ferma "installazione non riuscita: $mp non esiste." }
} else {
    Scrivi '   installato in precedenza'
}
# il servizio impiega qualche secondo a rispondere dopo l'installazione
$pronto = $false
for ($i = 0; $i -lt 30; $i++) {
    $r = Avvia-Multipass 'version' 30
    if ($r.Uscita -eq 0 -and $r.Testo -match 'multipassd') { $pronto = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $pronto) { Ferma "il servizio Multipass non risponde: $($r.Testo)" }
Scrivi "   $($r.Testo -replace '\s+', ' ')"
$drv = (Avvia-Multipass 'get local.driver' 30).Testo
if ($drv -ne 'hyperv') {
    Scrivi "   driver $drv, imposto hyperv"
    Avvia-Multipass 'set local.driver=hyperv' 60 | Out-Null
    Start-Sleep -Seconds 10
}

# ---------------------------------------------------------------------------
# 3. Rete del laboratorio: switch interno con indirizzo fisso per la postazione
# ---------------------------------------------------------------------------
Scrivi '3. Rete del laboratorio' 'Cyan'
if (-not (Get-VMSwitch -Name $Switch -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name $Switch -SwitchType Internal | Out-Null
    Scrivi "   switch $Switch creato"
} else { Scrivi "   switch $Switch gia' presente" }
$alias = "vEthernet ($Switch)"
if (-not (Get-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -PrefixLength 24 | Out-Null
    Scrivi "   indirizzo $IpHost assegnato alla postazione"
} else { Scrivi "   indirizzo $IpHost gia' presente" }
$reti = (Avvia-Multipass 'networks' 60).Testo
if ($reti -notmatch [regex]::Escape($Switch)) { Ferma "Multipass non vede lo switch $Switch." }

$Yaml = @'
#cloud-config
write_files:
  - path: /usr/local/sbin/ip-lab.sh
    permissions: '0755'
    content: |
      #!/bin/bash
      case "$(hostname)" in
        k8s-cp)  N=10 ;;
        k8s-w1)  N=11 ;;
        k8s-w2)  N=12 ;;
        k8s-cp2) N=13 ;;
        k8s-cp3) N=14 ;;
        k8s-lb)  N=15 ;;
        *) exit 0 ;;
      esac
      DEF=$(ip -4 route show default | awk '{print $5; exit}')
      LAB=$(ls /sys/class/net | grep -v -x -e lo -e "$DEF" | head -1)
      MAC=$(cat /sys/class/net/$LAB/address)
      cat > /etc/netplan/60-lab.yaml <<FINE
      network:
        version: 2
        ethernets:
          lab0:
            match:
              macaddress: "$MAC"
            dhcp4: false
            addresses: [172.16.90.$N/24]
      FINE
      chmod 600 /etc/netplan/60-lab.yaml
      netplan apply
runcmd:
  - /usr/local/sbin/ip-lab.sh
'@

# ---------------------------------------------------------------------------
# 4. File cloud-init (righe Unix, senza BOM)
# ---------------------------------------------------------------------------
Scrivi '4. File cloud-init' 'Cyan'
$CloudInit = Join-Path $Cartella $NomeCloudInit
$testo = $Yaml.Replace('__K8S__', $K8s) -replace "`r", ''
[IO.File]::WriteAllText($CloudInit, $testo, (New-Object Text.UTF8Encoding($false)))
Scrivi "   $CloudInit"

# ---------------------------------------------------------------------------
# 5. Creazione delle macchine
# ---------------------------------------------------------------------------
Scrivi "5. Creazione delle macchine: $($Nodi -join ', ')" 'Cyan'
foreach ($n in $Nodi) {
    if ((Avvia-Multipass "info $n" 60).Uscita -eq 0) { Scrivi "   ${n}: esiste gia', la salto" 'Yellow'; continue }
    $p = $Profili[$n]
    Scrivi "   ${n}: $($p.Cpu) CPU, $($p.Mem), 20G di disco, 172.16.90.$($p.N)..."
    $r = Avvia-Multipass "launch $Immagine --name $n --cpus $($p.Cpu) --memory $($p.Mem) --disk 20G --network name=$Switch,mode=manual --cloud-init `"$CloudInit`" --timeout $TimeoutLancio" ($TimeoutLancio + 300)
    if ($r.Uscita -eq 0) { Scrivi "   ${n}: creata" 'Green' }
    else { Scrivi "   ${n}: $($r.Testo)" 'Yellow' }
}

# ---------------------------------------------------------------------------
# 6. Verifica
# ---------------------------------------------------------------------------
Scrivi '6. Verifica' 'Cyan'
$problemi = 0
foreach ($n in $Nodi) {
    $atteso = "172.16.90.$($Profili[$n].N)"
    $r = Sul-Nodo $n 'cloud-init status --wait > /dev/null 2>&1; ip -4 -o addr show | grep -o "172\.16\.90\.[0-9]*" || true' $TimeoutLancio
    if ($r.Testo -notmatch [regex]::Escape($atteso)) {
        Scrivi "   ${n}: indirizzo fisso assente, rilancio ip-lab.sh" 'Yellow'
        $r = Sul-Nodo $n '/usr/local/sbin/ip-lab.sh; ip -4 -o addr show | grep -o "172\.16\.90\.[0-9]*" || true' 120
    }
    if ($r.Testo -match [regex]::Escape($atteso)) { Scrivi "   ${n}: indirizzo $atteso" 'Green' }
    else { Scrivi "   ${n}: indirizzo $atteso NON presente" 'Red'; $problemi++ }
    if (Test-Connection -ComputerName $atteso -Count 1 -Quiet) { Scrivi "   ${n}: risponde al ping dalla postazione" 'Green' }
    else { Scrivi "   ${n}: NON risponde al ping dalla postazione" 'Red'; $problemi++ }
    if ($ControlloNodo) {
        $c = Sul-Nodo $n $ControlloNodo 120
        if ($c.Testo -match 'PRONTO') { Scrivi "   ${n}: $(($c.Testo -split "`n")[-1])" 'Green' }
        else { Scrivi "   ${n}: preparazione incompleta, vedi /var/log/prepara-k8s.log sul nodo" 'Red'; $problemi++ }
    }
}
if ($problemi -gt 0) { Ferma "$problemi controlli non superati: snapshot non eseguito. Correggi e rilancia lo script." }

# ---------------------------------------------------------------------------
# 7. Snapshot
# ---------------------------------------------------------------------------
if ($SenzaSnapshot) {
    Scrivi '7. Snapshot saltato su richiesta' 'Yellow'
} else {
    Scrivi "7. Snapshot '$Snapshot'" 'Cyan'
    Avvia-Multipass "stop $($Nodi -join ' ')" 900 | Out-Null
    foreach ($n in $Nodi) {
        if ((Avvia-Multipass "info $n.$Snapshot" 60).Uscita -eq 0) { Scrivi "   ${n}: snapshot gia' presente" 'Yellow'; continue }
        $r = Avvia-Multipass "snapshot --name $Snapshot $n" 600
        if ($r.Uscita -eq 0) { Scrivi "   ${n}: snapshot $Snapshot" 'Green' } else { Scrivi "   ${n}: $($r.Testo)" 'Red' }
    }
    Avvia-Multipass "start $($Nodi -join ' ')" 900 | Out-Null
}

# ---------------------------------------------------------------------------
# Riepilogo
# ---------------------------------------------------------------------------
Scrivi 'Fatto.' 'Cyan'
Write-Host ''
Write-Host (Avvia-Multipass 'list' 60).Testo
Write-Host ''
Write-Host $Prossimo
Write-Host "Registro: $Log"
