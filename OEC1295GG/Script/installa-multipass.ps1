<#
.SYNOPSIS
  OEC129 Kubernetes for Administrators (CKA) - corso in 4 giorni.
  Installa Multipass con winget e verifica che il servizio risponda.
  Non crea macchine e non modifica la rete.

.DESCRIPTION
  Da eseguire in PowerShell come amministratore:

    powershell -ExecutionPolicy Bypass -File .\installa-multipass.ps1

  Si puo' rilanciare: se Multipass e' gia' installato, verifica solo il servizio.
#>

$ErrorActionPreference = 'Continue'
$mp = 'C:\Program Files\Multipass\bin\multipass.exe'

function Scrivi([string]$Testo, [string]$Colore = 'Gray') {
    Write-Host ('{0:HH:mm:ss}  {1}' -f (Get-Date), $Testo) -ForegroundColor $Colore
}
function Ferma([string]$Testo) {
    Scrivi "ERRORE: $Testo" 'Red'
    exit 1
}

# 1. Privilegi di amministratore
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Ferma 'avvia PowerShell come amministratore.' }

# 2. Virtualizzazione di Windows
Scrivi '1. Controllo della postazione' 'Cyan'
$vmcompute = Get-Service vmcompute -ErrorAction SilentlyContinue
if (-not $vmcompute) { Ferma 'servizio vmcompute assente: Hyper-V o la Piattaforma macchina virtuale non sono attivi.' }
Scrivi "   servizio vmcompute: $($vmcompute.Status)"

# 3. Installazione con winget
Scrivi '2. Multipass' 'Cyan'
if (Test-Path $mp) {
    Scrivi '   installato in precedenza'
} else {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Ferma 'winget non disponibile su questa postazione.' }
    Scrivi '   installazione con winget...'
    & winget install --id Canonical.Multipass --exact --silent --accept-package-agreements --accept-source-agreements
    if (-not (Test-Path $mp)) { Ferma "installazione non riuscita: $mp non esiste." }
    Scrivi '   installato' 'Green'
}

# 4. Il servizio risponde?
Scrivi '3. Servizio Multipass' 'Cyan'
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    $out = (& $mp version 2>&1 | Out-String)
    if ($LASTEXITCODE -eq 0 -and $out -match 'multipassd') { $ok = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ok) { Ferma "il servizio Multipass non risponde: $out" }
Scrivi ('   ' + ($out -replace '\s+', ' ').Trim()) 'Green'
$drv = (& $mp get local.driver 2>&1 | Out-String).Trim()
Scrivi "   driver: $drv"

Write-Host ''
Scrivi 'Fatto. Apri una NUOVA finestra di PowerShell: quella attuale potrebbe non trovare il comando multipass.' 'Cyan'
