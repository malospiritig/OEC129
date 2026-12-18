<#
.SYNOPSIS
  OEC129 Kubernetes for Administrators (CKA) - corso in 5 giorni.
  Installa Multipass con winget, crea la rete del laboratorio a indirizzi fissi
  e le macchine Ubuntu del cluster, CON i pacchetti di Kubernetes
  (containerd, kubeadm, kubelet, kubectl), SENZA kubeadm init ne' join.
  Equivale all'esercizio 2.1, all'esercizio 2.2 e ai passi 1-2 dell'esercizio 3.1.

.DESCRIPTION
  Da eseguire sulla postazione Windows 11, in PowerShell come amministratore:

    powershell -ExecutionPolicy Bypass -File .\crea-macchine-k8s.ps1

  Macchine del Giorno 5 (alta affidabilita'):

    powershell -ExecutionPolicy Bypass -File .\crea-macchine-k8s.ps1 -Nodi k8s-cp2,k8s-cp3,k8s-lb

  Lo script si puo' rilanciare: salta cio' che esiste gia'.
  Al termine ogni macchina ha uno snapshot 'preparato'.
  Il bilanciatore k8s-lb riceve solo i nomi in /etc/hosts.

.PARAMETER K8s
  Versione minore di Kubernetes per il repository dei pacchetti. Predefinito: v1.36.
.PARAMETER Nodi
  Macchine da creare. Predefinito: k8s-cp, k8s-w1, k8s-w2.
.PARAMETER Versione
  Patch esatta dei pacchetti, per esempio 1.36.8. Se manca e k8s-cp esiste gia',
  lo script legge la versione del cluster da k8s-cp: i nodi nuovi hanno la stessa.
.PARAMETER SenzaSnapshot
  Non prende lo snapshot finale.
#>
param(
    [string]$K8s = 'v1.36',
    [string[]]$Nodi = @('k8s-cp', 'k8s-w1', 'k8s-w2'),
    [string]$Versione = '',
    [switch]$SenzaSnapshot
)
$Snapshot      = 'preparato'
$NomeCloudInit = 'nodo-k8s.yaml'
$TimeoutLancio = 1800
$ControlloNodo = 'if [ -f /var/lib/prepara-k8s.done ]; then echo PRONTO $(kubeadm version -o short 2>/dev/null) kubelet $(systemctl is-enabled kubelet 2>/dev/null); fi'
$Prossimo      = "Macchine pronte. Entra in un nodo con: multipass shell k8s-cp`nNodi preparati, senza cluster. Prosegui con l'esercizio 3.1 dal passo 3 (kubeadm init) e poi il passo 5 (Calico)."
if ($Nodi -contains 'k8s-cp2' -or $Nodi -contains 'k8s-cp3') {
    $Prossimo = "Macchine pronte, con Kubernetes installato e senza join.`nProsegui con l'esercizio 16.2 dal passo 1 (HAProxy su k8s-lb); il passo 3 (prepara-nodo.sh) e' gia' fatto.`nRicorda: con sei macchine la memoria non basta, k8s-w2 deve restare fermo (multipass stop k8s-w2)."
}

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
if (-not $vmms -or $vmms.Status -ne 'Running') { Ferma 'Hyper-V non è attivo (servizio vmms assente o fermo).' }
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
    Scrivi '   già installato'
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
# L'archivio di Multipass spostato fuori da C: (MULTIPASS_STORAGE) deve essere
# scrivibile da SYSTEM, l'utente del servizio: altrimenti il lancio fallisce
# con "Failed to copy ... ubuntu-24.04-server-cloudimg-amd64.vhdx".
$archivio = [Environment]::GetEnvironmentVariable('MULTIPASS_STORAGE', 'Machine')
if ($archivio -and (Test-Path $archivio)) {
    $sys = New-Object Security.Principal.SecurityIdentifier('S-1-5-18')
    $scrive = (Get-Acl $archivio).Access | Where-Object {
        $id = $null
        try { $id = $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]) } catch { }
        $id -eq $sys -and $_.AccessControlType -eq 'Allow' -and
        ($_.FileSystemRights -band [Security.AccessControl.FileSystemRights]::Write)
    }
    if (-not $scrive) {
        Scrivi "   archivio di Multipass in $archivio senza permessi di scrittura per SYSTEM: li assegno" 'Yellow'
        & icacls $archivio /grant '*S-1-5-18:(OI)(CI)F' /T /C /Q | Out-Null
        & icacls $archivio /grant '*S-1-5-83-0:(OI)(CI)M' /T /C /Q | Out-Null
        Restart-Service Multipass -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 15
    } else { Scrivi "   archivio di Multipass in $archivio, permessi corretti" }
}

Scrivi '3. Rete del laboratorio' 'Cyan'
if (-not (Get-VMSwitch -Name $Switch -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name $Switch -SwitchType Internal | Out-Null
    Scrivi "   switch $Switch creato"
} else { Scrivi "   switch $Switch già presente" }
$alias = "vEthernet ($Switch)"
$altrove = @('ActiveStore', 'PersistentStore') | ForEach-Object {
    Get-NetIPAddress -IPAddress $IpHost -PolicyStore $_ -ErrorAction SilentlyContinue
} | Where-Object { $_.InterfaceAlias -ne $alias } | Select-Object -ExpandProperty InterfaceAlias -Unique
if ($altrove) {
    $chi = $altrove | Select-Object -First 1
    Ferma ("l'indirizzo $IpHost e' gia' assegnato a '$($altrove -join "', '")'. Due switch sulla stessa rete vanno in conflitto. " +
           "Se quel laboratorio ora non serve, togli l'indirizzo e rilancia lo script:  " +
           "Remove-NetIPAddress -InterfaceAlias `"$chi`" -IPAddress $IpHost -Confirm:`$false")
}
if (-not (Get-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -ErrorAction SilentlyContinue)) {
    # un resto rimasto solo nella configurazione salvata bloccherebbe New-NetIPAddress
    Remove-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -PolicyStore PersistentStore -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -PrefixLength 24 | Out-Null
    Scrivi "   indirizzo $IpHost assegnato alla postazione"
} else { Scrivi "   indirizzo $IpHost già presente" }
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
  - path: /usr/local/sbin/prepara-k8s.sh
    permissions: '0755'
    content: |
      #!/bin/bash
      # Preparazione del nodo: esercizio 2.2 e esercizio 3.1, passi 1 e 2.
      # Non esegue kubeadm init ne' kubeadm join.
      K8S=__K8S__
      exec >> /var/log/prepara-k8s.log 2>&1
      echo "== inizio $(date)"

      # nomi delle macchine e endpoint del cluster, anche nel modello di cloud-init
      if ! grep -q 'k8s-api' /etc/hosts; then
        for f in /etc/hosts /etc/cloud/templates/hosts.debian.tmpl; do
          cat >> "$f" <<FINE
      172.16.90.10  k8s-cp
      172.16.90.11  k8s-w1
      172.16.90.12  k8s-w2
      172.16.90.13  k8s-cp2
      172.16.90.14  k8s-cp3
      172.16.90.15  k8s-lb
      172.16.90.10  k8s-api
      FINE
        done
      fi

      # il bilanciatore non riceve Kubernetes: HAProxy si installa nell'esercizio 16.2
      if [ "$(hostname)" = "k8s-lb" ]; then
        touch /var/lib/prepara-k8s.done
        echo "== bilanciatore: solo i nomi"
        exit 0
      fi

      # swap, moduli, parametri di rete
      swapoff -a
      sed -i '/\sswap\s/ s/^/#/' /etc/fstab
      printf "overlay\nbr_netfilter\n" > /etc/modules-load.d/k8s.conf
      modprobe overlay
      modprobe br_netfilter
      cat > /etc/sysctl.d/k8s.conf <<FINE
      net.bridge.bridge-nf-call-iptables  = 1
      net.bridge.bridge-nf-call-ip6tables = 1
      net.ipv4.ip_forward                 = 1
      FINE
      sysctl --system > /dev/null

      # containerd con driver dei cgroup systemd
      export DEBIAN_FRONTEND=noninteractive
      for i in 1 2 3 4 5; do apt-get update -q && break; sleep 15; done
      apt-get install -y -q containerd apt-transport-https ca-certificates curl gpg
      mkdir -p /etc/containerd
      containerd config default > /etc/containerd/config.toml
      sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
      systemctl restart containerd
      systemctl enable containerd

      # kubeadm, kubelet, kubectl dalla versione minore del corso
      mkdir -p -m 755 /etc/apt/keyrings
      curl -fsSL --retry 5 https://pkgs.k8s.io/core:/stable:/$K8S/deb/Release.key \
        | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
      echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/$K8S/deb/ /" \
        > /etc/apt/sources.list.d/kubernetes.list
      for i in 1 2 3 4 5; do apt-get update -q && break; sleep 15; done
      VER=__VER__
      if [ -n "$VER" ]; then
        apt-get install -y -q kubelet="$VER-*" kubeadm="$VER-*" kubectl="$VER-*"
      else
        apt-get install -y -q kubelet kubeadm kubectl
      fi
      apt-mark hold kubelet kubeadm kubectl
      systemctl enable --now kubelet

      # indirizzo fisso del nodo per il kubelet
      IP=$(ip -4 -o addr show | awk '/172\.16\.90\./ {split($4, a, "/"); print a[1]}')
      echo "KUBELET_EXTRA_ARGS=--node-ip=$IP" > /etc/default/kubelet

      printf "runtime-endpoint: unix:///run/containerd/containerd.sock\nimage-endpoint: unix:///run/containerd/containerd.sock\n" > /etc/crictl.yaml

      # sui control plane, immagini scaricate in anticipo
      case "$(hostname)" in
        k8s-cp|k8s-cp2|k8s-cp3) kubeadm config images pull ${VER:+--kubernetes-version v$VER} ;;
      esac

      if [ -n "$IP" ] && systemctl is-enabled kubelet && kubeadm version -o short; then
        touch /var/lib/prepara-k8s.done
        echo "== nodo pronto $(date)"
      else
        echo "== nodo NON pronto $(date)"
      fi
runcmd:
  - /usr/local/sbin/ip-lab.sh
  - /usr/local/sbin/prepara-k8s.sh
'@

# ---------------------------------------------------------------------------
# 4. File cloud-init (righe Unix, senza BOM)
# ---------------------------------------------------------------------------
# Versione esatta dei pacchetti: se il cluster esiste gia', quella di k8s-cp,
# cosi' i nodi aggiunti hanno la stessa patch degli altri.
if (-not $Versione -and ($Nodi -notcontains 'k8s-cp')) {
    $rv = Avvia-Multipass 'exec k8s-cp -- kubeadm version -o short' 60
    if ($rv.Uscita -eq 0 -and $rv.Testo -match 'v(\d+\.\d+\.\d+)') { $Versione = $Matches[1] }
}
if ($Versione) {
    $Versione = $Versione.TrimStart('v')
    $minore = 'v' + ($Versione -replace '^(\d+\.\d+)\..*$', '$1')
    if ($minore -ne $K8s) { $K8s = $minore }
    Scrivi "   pacchetti di Kubernetes alla versione del cluster: $Versione"
} else {
    Scrivi "   pacchetti di Kubernetes: ultima patch disponibile di $K8s"
}

Scrivi '4. File cloud-init' 'Cyan'
$CloudInit = Join-Path $Cartella $NomeCloudInit
$testo = $Yaml.Replace('__K8S__', $K8s).Replace('__VER__', $Versione) -replace "`r", ''
[IO.File]::WriteAllText($CloudInit, $testo, (New-Object Text.UTF8Encoding($false)))
Scrivi "   $CloudInit"

# ---------------------------------------------------------------------------
# 5. Creazione delle macchine
# ---------------------------------------------------------------------------
Scrivi "5. Creazione delle macchine: $($Nodi -join ', ')" 'Cyan'
foreach ($n in $Nodi) {
    if ((Avvia-Multipass "info $n" 60).Uscita -eq 0) { Scrivi "   ${n}: esiste già, la salto" 'Yellow'; continue }
    $p = $Profili[$n]
    Scrivi "   ${n}: $($p.Cpu) CPU, $($p.Mem), 20G di disco, 172.16.90.$($p.N)..."
    $r = Avvia-Multipass "launch $Immagine --name $n --cpus $($p.Cpu) --memory $($p.Mem) --disk 20G --network name=$Switch,mode=manual --cloud-init `"$CloudInit`" --timeout $TimeoutLancio" ($TimeoutLancio + 300)
    if ($r.Uscita -eq 0) { Scrivi "   ${n}: creata" 'Green' }
    else {
        Scrivi "   ${n}: $($r.Testo)" 'Yellow'
        $consiglio = ''
        if ($r.Testo -match 'Failed to copy') {
            $dove = if ($archivio) { $archivio } else { 'C:\ProgramData\Multipass' }
            $consiglio = " Il servizio Multipass non riesce a scrivere nel suo archivio: controlla i permessi di SYSTEM con  icacls `"$dove`"."
        } elseif ($r.Testo -match 'vhdx failed|qemu-img') {
            $consiglio = ' Un antivirus blocca un componente di Multipass: escludi la cartella di Multipass e reinstallalo.'
        }
        Ferma ("creazione di $n non riuscita (messaggio sopra).$consiglio " +
               "Poi:  multipass delete --purge $n  e rilancia lo script.")
    }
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
        if ((Avvia-Multipass "info $n.$Snapshot" 60).Uscita -eq 0) { Scrivi "   ${n}: snapshot già presente" 'Yellow'; continue }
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
