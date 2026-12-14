<#
.SYNOPSIS
  OEC129 Kubernetes for Administrators (CKA) - corso in 4 giorni.
  Crea il cluster completo: Multipass, rete a indirizzi fissi, tre macchine
  Ubuntu con containerd, kubeadm, kubelet e kubectl, poi kubeadm init,
  kubeconfig, Calico e join dei due worker.
  Serve al docente o per recuperare una postazione: i partecipanti
  installano Kubernetes a mano negli esercizi 2.2 e 3.1.

.DESCRIPTION
  Da eseguire sulla postazione Windows 11, in PowerShell come amministratore:

    powershell -ExecutionPolicy Bypass -File .\crea-cluster.ps1

  Si puo' rilanciare: salta macchine, kubeadm init, Calico e join gia' fatti.
  Al termine ogni macchina ha uno snapshot 'cluster'.

.PARAMETER K8s
  Versione minore di Kubernetes. Predefinito: v1.36.
.PARAMETER Calico
  Versione di Calico. Predefinito: v3.30.0.
.PARAMETER Nodi
  Macchine. Predefinito: k8s-cp, k8s-w1, k8s-w2.
.PARAMETER SenzaSnapshot
  Non prende lo snapshot finale.
#>
param(
    [string]$K8s = 'v1.36',
    [string]$Calico = 'v3.30.0',
    [string[]]$Nodi = @('k8s-cp', 'k8s-w1', 'k8s-w2'),
    [switch]$SenzaSnapshot
)
$Snapshot      = 'cluster'
$PodCidr       = '192.168.0.0/16'
$NomeCloudInit = 'nodo-k8s.yaml'
$TimeoutLancio = 1800
$ControlloNodo = 'if [ -f /var/lib/prepara-k8s.done ]; then echo PRONTO $(kubeadm version -o short 2>/dev/null) kubelet $(systemctl is-enabled kubelet 2>/dev/null); fi'
$Prossimo      = "Cluster pronto. Entra nel control plane con: multipass shell k8s-cp`nPoi: kubectl get nodes"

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
if (-not $vmms -or $vmms.Status -ne 'Running') { Ferma 'Hyper-V non e attivo (servizio vmms assente o fermo).' }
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
    Scrivi '   gia installato'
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
} else { Scrivi "   switch $Switch gia presente" }
$alias = "vEthernet ($Switch)"
if (-not (Get-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceAlias $alias -IPAddress $IpHost -PrefixLength 24 | Out-Null
    Scrivi "   indirizzo $IpHost assegnato alla postazione"
} else { Scrivi "   indirizzo $IpHost gia presente" }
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
      apt-get install -y -q kubelet kubeadm kubectl
      apt-mark hold kubelet kubeadm kubectl
      systemctl enable --now kubelet

      # indirizzo fisso del nodo per il kubelet
      IP=$(ip -4 -o addr show | awk '/172\.16\.90\./ {split($4, a, "/"); print a[1]}')
      echo "KUBELET_EXTRA_ARGS=--node-ip=$IP" > /etc/default/kubelet

      printf "runtime-endpoint: unix:///run/containerd/containerd.sock\nimage-endpoint: unix:///run/containerd/containerd.sock\n" > /etc/crictl.yaml

      # sui control plane, immagini scaricate in anticipo
      case "$(hostname)" in
        k8s-cp|k8s-cp2|k8s-cp3) kubeadm config images pull ;;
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
    if ((Avvia-Multipass "info $n" 60).Uscita -eq 0) { Scrivi "   ${n}: esiste gia, la salto" 'Yellow'; continue }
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
# 7. Cluster: kubeadm init, kubeconfig, Calico, join dei worker
# ---------------------------------------------------------------------------
if ($Nodi -notcontains 'k8s-cp') {
    Scrivi '7. Cluster: k8s-cp non e'' fra i nodi indicati, nessun kubeadm init' 'Yellow'
} else {
    Scrivi '7. Cluster' 'Cyan'
    $cp = 'k8s-cp'

    # indirizzo fisso del control plane, se presente
    $r = Sul-Nodo $cp 'ip -4 -o addr show | grep -o "172\.16\.90\.10" | head -1 || true' 60
    $ipFisso = ($r.Testo -match '172\.16\.90\.10')
    $advertise = ''
    if ($ipFisso) { $advertise = '--apiserver-advertise-address=172.16.90.10' }
    Scrivi "   indirizzo fisso del control plane: $(if ($ipFisso) {'172.16.90.10'} else {'assente, uso quello predefinito'})"

    # kubeadm init, solo se il cluster non esiste ancora
    $r = Sul-Nodo $cp 'test -f /etc/kubernetes/admin.conf && echo ESISTE || echo NUOVO' 60
    if ($r.Testo -match 'ESISTE') {
        Scrivi '   cluster gia'' inizializzato, salto kubeadm init' 'Yellow'
    } else {
        Scrivi '   kubeadm init (alcuni minuti)...'
        $init = "kubeadm init --control-plane-endpoint k8s-api:6443 --upload-certs --pod-network-cidr=$PodCidr $advertise > /root/kubeadm-init.log 2>&1; echo USCITA=`$?"
        $r = Sul-Nodo $cp $init 1200
        if ($r.Testo -notmatch 'USCITA=0') {
            $coda = (Sul-Nodo $cp 'tail -15 /root/kubeadm-init.log' 60).Testo
            Ferma "kubeadm init non riuscito. Ultime righe del registro /root/kubeadm-init.log:`n$coda"
        }
        Scrivi '   kubeadm init completato' 'Green'
    }

    # kubeconfig per l'utente ubuntu
    Sul-Nodo $cp 'mkdir -p /home/ubuntu/.kube && cp -f /etc/kubernetes/admin.conf /home/ubuntu/.kube/config && chown -R ubuntu:ubuntu /home/ubuntu/.kube' 60 | Out-Null
    Scrivi '   kubeconfig copiato in /home/ubuntu/.kube/config' 'Green'

    # Calico
    $k = 'export KUBECONFIG=/etc/kubernetes/admin.conf; '
    $r = Sul-Nodo $cp ($k + 'kubectl get ds calico-node -n kube-system > /dev/null 2>&1 && echo ESISTE || echo NUOVO') 60
    if ($r.Testo -match 'ESISTE') {
        Scrivi '   Calico gia'' installato' 'Yellow'
    } else {
        $r = Sul-Nodo $cp ($k + "kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/$Calico/manifests/calico.yaml > /dev/null && echo OK") 300
        if ($r.Testo -notmatch 'OK') { Ferma "installazione di Calico non riuscita: $($r.Testo)" }
        Scrivi "   Calico $Calico applicato" 'Green'
    }
    if ($ipFisso) {
        Sul-Nodo $cp ($k + 'kubectl -n kube-system set env daemonset/calico-node IP_AUTODETECTION_METHOD=cidr=172.16.90.0/24') 120 | Out-Null
        Scrivi '   Calico vincolato alla rete 172.16.90.0/24' 'Green'
    }

    # join dei worker
    $r = Sul-Nodo $cp 'kubeadm token create --print-join-command' 120
    $join = ([regex]::Match($r.Testo, 'kubeadm join .*')).Value.Trim()
    if (-not $join) { Ferma "comando di join non ottenuto: $($r.Testo)" }
    foreach ($w in ($Nodi | Where-Object { $_ -like 'k8s-w*' })) {
        $s = Sul-Nodo $w 'test -f /etc/kubernetes/kubelet.conf && echo ESISTE || echo NUOVO' 60
        if ($s.Testo -match 'ESISTE') { Scrivi "   ${w}: gia' nel cluster" 'Yellow'; continue }
        $s = Sul-Nodo $w "$join > /root/kubeadm-join.log 2>&1; echo USCITA=`$?" 600
        if ($s.Testo -match 'USCITA=0') { Scrivi "   ${w}: join completato" 'Green' }
        else { Ferma "${w}: join non riuscito, vedi /root/kubeadm-join.log sul nodo" }
    }

    # attesa dei nodi Ready
    Scrivi '   attesa dei nodi Ready (fino a 10 minuti)...'
    $attesi = @($Nodi | Where-Object { $_ -eq 'k8s-cp' -or $_ -like 'k8s-w*' }).Count
    $pronti = 0
    for ($i = 0; $i -lt 60; $i++) {
        $r = Sul-Nodo $cp ($k + 'kubectl get nodes --no-headers 2>/dev/null | grep -cw Ready || true') 60
        $m = [regex]::Match($r.Testo, '\d+')
        if ($m.Success) { $pronti = [int]$m.Value }
        if ($pronti -ge $attesi) { break }
        Start-Sleep -Seconds 10
    }
    $stato = (Sul-Nodo $cp ($k + 'kubectl get nodes -o wide') 60).Testo
    Write-Host $stato
    if ($pronti -lt $attesi) { Ferma "nodi Ready: $pronti su $attesi. Controlla con kubectl get pods -A su k8s-cp." }
    Scrivi "   $pronti nodi Ready" 'Green'
}

# ---------------------------------------------------------------------------
# 8. Snapshot
# ---------------------------------------------------------------------------
if ($SenzaSnapshot) {
    Scrivi '8. Snapshot saltato su richiesta' 'Yellow'
} else {
    Scrivi "8. Snapshot '$Snapshot'" 'Cyan'
    Avvia-Multipass "stop $($Nodi -join ' ')" 900 | Out-Null
    foreach ($n in $Nodi) {
        if ((Avvia-Multipass "info $n.$Snapshot" 60).Uscita -eq 0) { Scrivi "   ${n}: snapshot gia presente" 'Yellow'; continue }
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
