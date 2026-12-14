# Workbook Giorno 1 — Fondamenti e installazione

Kubernetes for Administrators (CKA) · Corso in 5 giorni · Esercizi 2.1, 2.2, 3.1, 3.2 · Ripasso in stile esame

---

## Come usare questo workbook

Ogni esercizio è diviso in passi numerati. Ogni passo ha la stessa struttura:

- **Su quale macchina**: il nodo su cui eseguire i comandi, oppure PowerShell sulla postazione Windows.
- **Che cosa fai**: lo scopo del passo, in una o due frasi.
- **Comandi**: da eseguire nell'ordine indicato.
- **Esito atteso**: che cosa devi vedere se tutto è andato bene.
- **Se non corrisponde**: le cause più frequenti e come rimediare.
- **Perché conta**: solo nei passi chiave, il motivo per cui il passo esiste.

I file YAML li scrivi tu, partendo da un comando che li genera o seguendo la spiegazione campo per campo. Oggi i comandi sono già scritti nel workbook: i file YAML da scrivere arrivano dal Giorno 2.

Quando ti blocchi, scrivi in chat il numero dell'esercizio e del passo, per esempio *3.1, passo 3*, e il messaggio di errore.

---

## Prima di iniziare

### La tua postazione

Lavori su una macchina virtuale Windows 11, con Hyper-V e WSL 2 già attivi. Le tre macchine Linux del cluster non esistono ancora: le crea, con Multipass, lo script `crea-macchine.ps1` nell'esercizio 2.1. Su quelle macchine installi poi Kubernetes a mano, passo per passo, negli esercizi 2.2 e 3.1. Il quinto giorno lo stesso script crea altre tre macchine, per l'alta affidabilità.

Le macchine del laboratorio hanno indirizzi fissi, su una rete interna della postazione:

| Nome del nodo | Ruolo | Indirizzo IP |
|---|---|---|
| — | La postazione Windows | `172.16.90.1` |
| `k8s-cp` | Control plane | `172.16.90.10` |
| `k8s-w1` | Worker | `172.16.90.11` |
| `k8s-w2` | Worker | `172.16.90.12` |
| `k8s-cp2` | Control plane aggiuntivo, dal Giorno 5 | `172.16.90.13` |
| `k8s-cp3` | Control plane aggiuntivo, dal Giorno 5 | `172.16.90.14` |
| `k8s-lb` | Bilanciatore, dal Giorno 5 | `172.16.90.15` |

Annota i due valori che il docente comunica all'inizio del corso:

| Valore | Dove si usa | Valore del corso |
|---|---|---|
| Versione minore di Kubernetes | Repository dei pacchetti, esercizio 3.1 passo 2 | ____________ (per esempio `v1.36`) |
| Versione di Calico | Plug-in di rete, esercizio 3.1 passo 5 | ____________ |

### Due tipi di finestra

In questo corso usi due tipi di finestra di terminale, entrambe in Windows Terminal:

- **PowerShell come amministratore**, per i comandi di Windows e di Multipass. Il prompt inizia con `PS C:\`.
- **Una finestra per ogni nodo**, aperta con `multipass shell <nome del nodo>`. Il prompt mostra il nome del nodo, per esempio `ubuntu@k8s-cp:~$`.

Prima di eseguire un comando, controlla il prompt. Lavorare nella finestra sbagliata è la causa più frequente di comandi eseguiti sulla macchina sbagliata.

### Ogni mattina

Le macchine del cluster non ripartono da sole quando la postazione si riaccende. All'inizio di ogni giornata, in PowerShell:

```powershell
multipass start --all
multipass list
```

Tutte le macchine devono essere `Running`. Il cluster torna pronto dopo uno o due minuti.

---

# Esercizio 2.1 — Creare le macchine con lo script

**Durata**: 40 minuti, dalle 10:15: trenta prima della pausa, dieci dopo. Lo script lavora per circa quindici minuti: se alle 10:45 non ha finito, prosegue da solo durante la pausa, e completi i passi 3 e 4 alla ripresa.
**Obiettivo**: tre macchine Ubuntu, `k8s-cp`, `k8s-w1` e `k8s-w2`, con indirizzo fisso e uno snapshot del loro stato iniziale. Kubernetes lo installerai tu, a mano, negli esercizi 2.2 e 3.1.

Tutti i passi di questo esercizio si eseguono in **PowerShell come amministratore**: tasto destro sul pulsante Start, *Terminale (amministratore)*.

### Che cosa fa lo script

Lo script `crea-macchine.ps1` prepara il laboratorio in un solo comando, senza installare nulla di Kubernetes:

1. controlla che Hyper-V sia attivo e ferma WSL 2, per liberare memoria;
2. installa Multipass con winget;
3. crea lo switch Hyper-V interno `k8s-lab` e dà alla postazione l'indirizzo `172.16.90.1`;
4. scrive il file cloud-init `C:\k8s-lab\nodo.yaml`, che assegna a ogni macchina il suo indirizzo fisso;
5. crea le tre macchine e controlla indirizzi e ping;
6. salva uno snapshot `iniziale` di ogni macchina.

**Perché gli indirizzi fissi**: Multipass collega ogni macchina al *Default Switch* di Hyper-V, che dà accesso a Internet ma cambia rete a ogni riavvio della postazione. Gli indirizzi dei nodi finiscono nei certificati e nella configurazione di Kubernetes: se cambiano, il cluster non riparte. Ogni macchina ha quindi due schede di rete: la prima, sul *Default Switch*, per Internet; la seconda, su `k8s-lab`, con l'indirizzo fisso della tabella di *Prima di iniziare*.

### Passo 1 — Salvare lo script

**Che cosa fai**: metti lo script nella cartella `C:\k8s-lab`.

Il docente ti fornisce il file `crea-macchine.ps1`. Se non lo hai, crealo tu: apri il Blocco note, incolla l'intero contenuto dell'appendice C e salvalo come `C:\k8s-lab\crea-macchine.ps1`.

**Comandi**:

```powershell
New-Item -ItemType Directory -Force C:\k8s-lab | Out-Null
notepad C:\k8s-lab\crea-macchine.ps1
```

Dopo il salvataggio:

```powershell
Get-Item C:\k8s-lab\crea-macchine.ps1 | Select-Object Name, Length
```

**Esito atteso**: il file esiste e misura circa 12 KB.

### Passo 2 — Lanciare lo script

**Comandi**:

```powershell
cd C:\k8s-lab
powershell -ExecutionPolicy Bypass -File .\crea-macchine.ps1
```

**Esito atteso**: righe numerate da 1 a 7, in verde quelle riuscite. Al termine lo script mostra l'elenco delle macchine, con *Fatto.* e il percorso del registro, `C:\k8s-lab\crea-macchine.log`.

**Se non corrisponde**: lo script si ferma con una riga rossa che inizia con *ERRORE*. Le cause più frequenti:

- *avvia PowerShell come amministratore*: la finestra non è elevata. Aprine una come amministratore e ripeti.
- *Hyper-V non attivo*: segnalalo al docente.
- *installazione non riuscita* o *il servizio Multipass non risponde*: ripeti il comando. Lo script salta ciò che esiste già.
- Una riga gialla con *Conversion of image to vhdx failed*: l'antivirus ha bloccato un componente di Multipass. Segnalalo al docente.
- *controlli non superati: snapshot non eseguito*: una macchina non ha l'indirizzo fisso o non risponde. Ripeti il comando; se l'errore resta, segnalalo al docente con il registro.

**Perché conta**: lo script si può rilanciare quante volte serve. Ogni volta controlla che cosa esiste già e completa solo ciò che manca.

### Passo 3 — Verificare le macchine

**Comandi**:

```powershell
multipass list
multipass list --snapshots
ping -n 2 172.16.90.10
multipass exec k8s-w1 -- ping -c 2 172.16.90.10
```

**Esito atteso**: le tre macchine sono `Running`, ciascuna con due indirizzi IPv4: uno della rete del *Default Switch* e uno `172.16.90.x`, come nella tabella di *Prima di iniziare*. Tre snapshot `iniziale`. I ping rispondono.

### Passo 4 — Aprire una scheda per nodo

**Che cosa fai**: apri tre nuove schede di Windows Terminal (`Ctrl+Maiusc+T`) e in ciascuna entri in un nodo.

```powershell
multipass shell k8s-cp      # nella prima scheda
multipass shell k8s-w1      # nella seconda scheda
multipass shell k8s-w2      # nella terza scheda
```

Rinomina ogni scheda con il nome del nodo: tasto destro sul titolo, *Rinomina scheda*. Lascia aperta anche la scheda di PowerShell.

Infine, in ciascuna delle tre schede dei nodi, configura l'editor `vim` perché inserisca due spazi al posto delle tabulazioni:

```bash
cat <<'EOF' >> ~/.vimrc
set expandtab tabstop=2 shiftwidth=2 autoindent
EOF
```

Se preferisci `nano`, funziona allo stesso modo: ricordati di non usare il tasto Tab nei file YAML.

**Esito atteso**: ogni scheda ha il prompt del proprio nodo, per esempio `ubuntu@k8s-cp:~$`.

**Perché conta**: da qui in avanti lavori in queste schede. Per riportare un nodo allo stato appena creato, in PowerShell: `multipass stop k8s-w1`, poi `multipass restore k8s-w1.iniziale --destructive` e `multipass start k8s-w1`. La procedura completa è nell'appendice A.

---

# Esercizio 2.2 — Preparare i nodi

**Durata**: 20 minuti, dalle 11:10.
**Obiettivo**: tre nodi pronti per Kubernetes, con un nome comune per il cluster, `k8s-api`.

### Passo 1 — Controllare il nome di ogni macchina

**Su quale macchina**: tutte e tre.

**Che cosa fai**: Multipass ha già dato a ogni macchina il nome dell'istanza. Verifichi che nome e indirizzo fisso corrispondano.

**Comandi**:

```bash
hostname
ip -br -4 addr
```

**Esito atteso**: `hostname` risponde con il nome del nodo. `ip` mostra due schede con un indirizzo IPv4: `eth0`, sulla rete del *Default Switch*, e una seconda scheda con l'indirizzo `172.16.90.x` del nodo.

**Se non corrisponde**: manca l'indirizzo `172.16.90.x`. Rilancia lo script dell'esercizio 2.1: controlla e corregge gli indirizzi.

### Passo 2 — Scrivere i nomi in `/etc/hosts`

**Su quale macchina**: tutte e tre.

**Che cosa fai**: ogni macchina deve risolvere i nomi delle altre e il nome `k8s-api`, che per ora punta al control plane. Sarà l'indirizzo del cluster. Scrivi subito anche le tre macchine del Giorno 5.

**Comandi**:

```bash
cat <<'EOF' | sudo tee -a /etc/hosts /etc/cloud/templates/hosts.debian.tmpl
172.16.90.10  k8s-cp
172.16.90.11  k8s-w1
172.16.90.12  k8s-w2
172.16.90.13  k8s-cp2
172.16.90.14  k8s-cp3
172.16.90.15  k8s-lb
172.16.90.10  k8s-api
EOF
```

**Esito atteso**:

```bash
getent hosts k8s-api     # 172.16.90.10    k8s-api
ping -c1 k8s-w1          # risponde
```

**Se non corrisponde**: `getent` non risponde, o risponde con un altro indirizzo: la riga non è stata scritta, oppure il nome compare anche su una riga precedente. Apri il file con `sudo vim /etc/hosts` e lascia una sola riga per nome.

**Perché conta**: nell'esercizio 3.1 il cluster nasce con l'endpoint `k8s-api:6443`. Il quinto giorno ripunterai questo nome a un bilanciatore, e il cluster diventerà ridondato senza reinstallare nulla. Le righe vanno scritte in due file: nelle macchine di Multipass cloud-init rigenera `/etc/hosts` a ogni avvio, partendo dal modello `hosts.debian.tmpl`. Scritte solo in `/etc/hosts`, sparirebbero al primo riavvio.

### Passo 3 — Disattivare lo swap, caricare i moduli, impostare la rete

**Su quale macchina**: tutte e tre.

**Che cosa fai**: disattivi lo swap, carichi i moduli del kernel che servono ai container e alla rete, imposti i parametri di rete. Ogni impostazione viene scritta anche in un file, perché sopravviva al riavvio.

**Comandi**:

```bash
# 1. swap: disattivato ora e al prossimo avvio
sudo swapoff -a
sudo sed -i '/\sswap\s/ s/^/#/' /etc/fstab

# 2. moduli del kernel
cat <<'EOF' | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF
sudo modprobe overlay
sudo modprobe br_netfilter

# 3. parametri di rete
cat <<'EOF' | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sudo sysctl --system
```

**Esito atteso**:

```bash
swapon --show                           # nessuna riga
lsmod | grep -E 'overlay|br_netfilter'  # due righe
sysctl net.ipv4.ip_forward              # net.ipv4.ip_forward = 1
```

Le macchine di Multipass nascono senza swap: il primo comando serve per le installazioni su macchine diverse, dove lo swap è attivo.

**Se non corrisponde**: `modprobe` risponde *Module not found*: segnalalo al docente.

### Passo 4 — Provare il riavvio

**Su quale macchina**: `k8s-w2`, riavviata dalla scheda di PowerShell.

**Comandi**: in PowerShell.

```powershell
multipass restart k8s-w2
```

Attendi un minuto, poi rientra nel nodo con `multipass shell k8s-w2` e ripeti i controlli dei passi 1, 2 e 3.

**Esito atteso**: stessi risultati di prima del riavvio: indirizzo `172.16.90.12`, `getent hosts k8s-api` risponde, swap assente, moduli caricati.

**Perché conta**: se imposti questi valori solo in memoria, il nodo funziona oggi e torna NotReady al primo riavvio. Scoprirlo adesso costa un minuto; scoprirlo con il cluster installato costa un nodo da riparare.

---

# Esercizio 3.1 — Costruire il cluster con kubeadm

**Durata**: 135 minuti (45 prima di pranzo, dalle 12:15, e 90 dopo, fino alla pausa delle 15:30). Il tempo in più serve a chi incontra un problema: chi termina prima esegue il controllo finale del passo 7 su tutti e tre i nodi.
**Obiettivo**: un cluster con un control plane e due worker, tutti nello stato Ready, con l'endpoint `k8s-api`.

I nodi sono già preparati dall'esercizio 2.2.

### Passo 1 — Installare e configurare containerd

**Su quale macchina**: tutte e tre.

**Che cosa fai**: installi il runtime dei container, generi il suo file di configurazione e imposti il driver dei cgroup su systemd, lo stesso usato dal kubelet.

**Comandi**:

```bash
sudo apt-get update
sudo apt-get install -y containerd

sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml

sudo systemctl restart containerd
sudo systemctl enable containerd
```

**Esito atteso**:

```bash
grep SystemdCgroup /etc/containerd/config.toml   # SystemdCgroup = true
systemctl is-active containerd                   # active
```

**Se non corrisponde**:

- `grep` non trova alcuna riga: la versione di containerd installata non scrive quell'opzione nel file predefinito. Chiedi al docente la riga da aggiungere nella sezione `runc.options`.
- `grep` mostra `false`: il comando `sed` non è stato eseguito con `sudo`. Ripetilo.

**Perché conta**: con due driver diversi il control plane parte e poi si riavvia di continuo. È l'errore di installazione più difficile da riconoscere.

### Passo 2 — Installare kubeadm, kubelet e kubectl

**Su quale macchina**: tutte e tre.

**Che cosa fai**: aggiungi il repository ufficiale dei pacchetti di Kubernetes per la versione minore del corso, installi i tre pacchetti e ne blocchi la versione.

**Comandi** (sostituisci `v1.36` con la versione annotata in *Prima di iniziare*):

```bash
K8S=v1.36

sudo apt-get install -y apt-transport-https ca-certificates curl gpg
sudo mkdir -p -m 755 /etc/apt/keyrings
curl -fsSL https://pkgs.k8s.io/core:/stable:/$K8S/deb/Release.key \
  | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/$K8S/deb/ /" \
  | sudo tee /etc/apt/sources.list.d/kubernetes.list

sudo apt-get update
sudo apt-get install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl
sudo systemctl enable --now kubelet
```

Configura anche `crictl`, il client del runtime che userai nel modulo 4:

```bash
cat <<'EOF' | sudo tee /etc/crictl.yaml
runtime-endpoint: unix:///run/containerd/containerd.sock
image-endpoint: unix:///run/containerd/containerd.sock
EOF
```

**Esito atteso**:

```bash
kubeadm version -o short          # la versione del corso, per esempio v1.36.x
apt-mark showhold                 # kubeadm, kubectl, kubelet
systemctl is-enabled kubelet      # enabled
```

`systemctl status kubelet` mostra il servizio che si riavvia ogni pochi secondi. È normale: il kubelet non ha ancora una configurazione e la riceverà al passo 3 o al passo 6.

**Se non corrisponde**:

- `apt-get update` segnala un errore di firma: il file della chiave non è stato scritto. Ripeti il comando `curl ... | sudo gpg`.
- `apt-get install` non trova i pacchetti: controlla il valore di `K8S` e la riga in `/etc/apt/sources.list.d/kubernetes.list`.

Infine dici al kubelet quale indirizzo usare per il nodo. Senza questa riga sceglierebbe quello della prima scheda, `eth0`, che cambia a ogni riavvio della postazione:

```bash
IP=$(ip -4 -o addr show | awk '/172\.16\.90\./ {split($4, a, "/"); print a[1]}')
echo "KUBELET_EXTRA_ARGS=--node-ip=$IP" | sudo tee /etc/default/kubelet
```

La risposta è una riga `KUBELET_EXTRA_ARGS=--node-ip=172.16.90.x`, con l'indirizzo del nodo. Il kubelet legge questo file a ogni avvio: il nodo si registrerà nel cluster con l'indirizzo fisso.

**Suggerimento**: sul control plane, finito questo passo, esegui subito `sudo kubeadm config images pull`. Scarica le immagini del control plane mentre prepari i worker, e il passo 3 sarà più rapido.

### Passo 3 — Inizializzare il control plane

**Su quale macchina**: solo `k8s-cp`.

**Che cosa fai**: esegui `kubeadm init` con l'endpoint `k8s-api`, l'intervallo di indirizzi dei Pod e l'indirizzo del control plane. Al termine salvi il comando di join.

**Comandi**:

```bash
sudo kubeadm init \
  --control-plane-endpoint k8s-api:6443 \
  --upload-certs \
  --pod-network-cidr=192.168.0.0/16 \
  --apiserver-advertise-address=172.16.90.10 \
  | tee ~/kubeadm-init.log
```

Mentre il comando lavora, osserva le fasi fra parentesi quadre: `[preflight]`, `[certs]`, `[kubeconfig]`, `[control-plane]`, `[etcd]`, `[bootstrap-token]`, `[addons]`.

**Esito atteso**: l'ultima parte dell'output contiene *Your Kubernetes control-plane has initialized successfully!* e due comandi `kubeadm join`. Il primo, con `--control-plane`, aggiunge control plane: lo userai il quinto giorno. Il secondo serve ai worker. Salva quello dei worker, l'ultimo:

```bash
grep -A2 'kubeadm join' ~/kubeadm-init.log | tail -3 > ~/join.txt
cat ~/join.txt
```

**Se non corrisponde**:

- Il preflight si ferma con *[ERROR Swap]*, *[ERROR FileContent--proc-sys-net-ipv4-ip_forward]* o simili: il messaggio indica il requisito dell'esercizio 2.2 non soddisfatto. Correggilo e ripeti il comando.
- Il comando resta fermo su *waiting for the kubelet to boot up the control plane* e dopo quattro minuti fallisce: quasi sempre il driver dei cgroup. Ricontrolla il passo 1, poi esegui `sudo kubeadm reset -f` e ripeti questo passo.
- Il preflight segnala porte occupate o file già presenti: c'è un tentativo precedente. Esegui `sudo kubeadm reset -f` e ripeti.

**Perché conta**: il comando di join serve al passo 6. Se lo perdi, lo rigeneri con `sudo kubeadm token create --print-join-command`.

### Passo 4 — Configurare kubectl e controllare il nodo

**Su quale macchina**: solo `k8s-cp`, come utente normale.

**Che cosa fai**: copi le credenziali dell'amministratore nella tua cartella personale, così `kubectl` sa come raggiungere il cluster.

**Comandi**:

```bash
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config

kubectl get nodes
kubectl get pods -n kube-system
```

**Esito atteso**:

```
NAME     STATUS     ROLES           AGE   VERSION
k8s-cp   NotReady   control-plane   1m    v1.36.x
```

Il nodo è **NotReady** e i due Pod di `coredns` sono **Pending**. È il risultato corretto: manca la rete dei Pod, che installi nel passo 5.

**Se non corrisponde**:

- `kubectl` risponde *The connection to the server localhost:8080 was refused*: il file `~/.kube/config` non esiste o non è leggibile. Ripeti i tre comandi.
- `kubectl` risponde *permission denied* sul file: manca il comando `chown`.

Aggiungi ora alcuni alias che userai per tutto il corso:

```bash
cat <<'EOF' >> ~/.bashrc
alias k=kubectl
export do="--dry-run=client -o yaml"
source <(kubectl completion bash)
complete -o default -F __start_kubectl k
EOF
source ~/.bashrc
```

### Passo 5 — Installare Calico

**Su quale macchina**: solo `k8s-cp`.

**Che cosa fai**: installi il plug-in di rete. Calico gira come DaemonSet, con un Pod su ogni nodo.

**Comandi** (sostituisci la versione con quella annotata in *Prima di iniziare*):

```bash
CALICO=<versione di Calico, per esempio v3.30.0>
kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/$CALICO/manifests/calico.yaml
kubectl -n kube-system set env daemonset/calico-node IP_AUTODETECTION_METHOD=cidr=172.16.90.0/24

kubectl get pods -n kube-system -w
```

Premi `Ctrl+C` quando tutti i Pod sono Running.

**Esito atteso**: dopo uno o due minuti i Pod `calico-node` e `calico-kube-controllers` sono **Running**, i Pod di `coredns` passano a **Running**, e:

```bash
kubectl get nodes
# k8s-cp   Ready   control-plane   ...
```

**Se non corrisponde**:

- I Pod di Calico restano in `Init` o `ContainerCreating`: le immagini si stanno scaricando. Controlla con `kubectl describe pod -n kube-system <nome del Pod>`, nella sezione *Events*.
- `calico-node` è in `CrashLoopBackOff`: leggi il motivo con `kubectl logs -n kube-system <nome del Pod> -c calico-node`. Segnala il messaggio al docente.

- `calico-node` resta `0/1` con il messaggio *BIRD is not ready*: Calico ha scelto la scheda sbagliata. Controlla che il comando `set env` sia stato eseguito: `kubectl -n kube-system get ds calico-node -o yaml | grep -A1 IP_AUTODETECTION`.

**Perché conta**: ogni nodo ha due schede di rete. Il comando `set env` dice a Calico di usare quella della rete `172.16.90.0/24`, la stessa del cluster.

**Attenzione**: non installare un secondo plug-in di rete per prova. Due plug-in si contendono gli indirizzi e la rete smette di funzionare.

### Passo 6 — Aggiungere i worker

**Su quale macchina**: `k8s-w1` e `k8s-w2`.

**Che cosa fai**: esegui su ogni worker il comando di join salvato al passo 3, come root.

**Comandi**: copia il contenuto di `~/join.txt` dal control plane e eseguilo con `sudo`:

```bash
sudo kubeadm join k8s-api:6443 --token <token> \
  --discovery-token-ca-cert-hash sha256:<hash>
```

**Esito atteso**: *This node has joined the cluster*. Dal control plane:

```bash
kubectl get nodes -w
```

I due worker compaiono come **NotReady** e diventano **Ready** quando `calico-node` parte anche su di loro.

**Se non corrisponde**:

- *couldn't validate the identity of the API Server* o *token not found*: il token è scaduto o è stato copiato male. Sul control plane genera un comando nuovo con `sudo kubeadm token create --print-join-command`.
- *connection refused* o *i/o timeout* verso la porta 6443: il worker non raggiunge il control plane. Verifica con `nc -zv k8s-api 6443`.
- *no such host* su `k8s-api`: manca la riga in `/etc/hosts` del worker. Esercizio 2.2, passo 2.
- Messaggi su porte occupate o file già presenti: stai eseguendo il join sul control plane. Controlla la finestra.

### Passo 7 — Verificare il cluster

**Su quale macchina**: `k8s-cp`.

**Comandi**:

```bash
kubectl get nodes -o wide
kubectl get pods -A
```

**Esito atteso**: tre nodi **Ready**, con `INTERNAL-IP` uguale a `172.16.90.10`, `.11` e `.12`. Nessun Pod in `Pending`, `CrashLoopBackOff` o `Error`. Nella colonna `RESTARTS` dei Pod del control plane, valori bassi e stabili.

**Se non corrisponde**: un nodo ha `INTERNAL-IP` diverso da `172.16.90.x`. Manca il file `/etc/default/kubelet` del passo 2. Scrivilo su quel nodo e riavvia il kubelet con `sudo systemctl restart kubelet`.

Il cluster che hai costruito si usa per tutti e quattro i giorni del corso. Non cancellarlo. A fine giornata puoi spegnere la postazione: la mattina dopo, `multipass start --all`.

**Se alle 14:45 il cluster non è completo**: usa la procedura di recupero dell'appendice A.

---

# Esercizio 3.2 — Gestire il cluster con kubeadm

**Durata**: 30 minuti, dalle 15:45.
**Obiettivo**: leggere token, certificati e configurazione del tuo cluster, e verificare che l'endpoint `k8s-api` sia ovunque.

L'esercizio legge soltanto: non cambia nulla nel cluster.

### Passo 1 — I token di join

**Su quale macchina**: `k8s-cp`.

**Comandi**:

```bash
sudo kubeadm token list
```

**Esito atteso**: almeno un token, con la colonna `TTL` che indica il tempo rimasto, meno di 24 ore.

**Annota**: fra quante ore scade il token creato da `kubeadm init`? ______________________

### Passo 2 — Un token nuovo

**Comandi**:

```bash
sudo kubeadm token create --print-join-command
sudo kubeadm token list
```

**Esito atteso**: un comando `kubeadm join k8s-api:6443 --token ... --discovery-token-ca-cert-hash sha256:...` completo, e due token nell'elenco.

**Perché conta**: è il modo di aggiungere un nodo a un cluster installato da più di un giorno. All'esame si chiede spesso.

### Passo 3 — La scadenza dei certificati

**Comandi**:

```bash
sudo kubeadm certs check-expiration
```

**Esito atteso**: una tabella con un certificato per riga. I certificati dei componenti scadono fra circa un anno; le autorità di certificazione (`ca`, `etcd-ca`, `front-proxy-ca`) fra circa dieci.

**Annota**: in che data scade il certificato `apiserver`? ______________________

### Passo 4 — La configurazione salvata da kubeadm

**Comandi**:

```bash
kubectl -n kube-system get configmap kubeadm-config -o yaml \
  | grep -E 'controlPlaneEndpoint|podSubnet|kubernetesVersion'
```

**Esito atteso**:

```
controlPlaneEndpoint: k8s-api:6443
kubernetesVersion: v1.36.x
  podSubnet: 192.168.0.0/16
```

**Se non corrisponde**: `controlPlaneEndpoint` manca o contiene un indirizzo IP. Il cluster è stato creato senza l'opzione `--control-plane-endpoint`. Funziona, ma l'esercizio 16.2 del quinto giorno non sarà possibile: segnalalo al docente, che ti indicherà quando reinstallare con l'appendice A.

### Passo 5 — Il nome nel certificato dell'API server

**Comandi**:

```bash
sudo openssl x509 -noout -ext subjectAltName -in /etc/kubernetes/pki/apiserver.crt
```

**Esito atteso**: fra i nomi compaiono `DNS:k8s-api`, `DNS:k8s-cp` e l'indirizzo del control plane.

**Perché conta**: un client accetta il certificato solo se il nome con cui si collega è nell'elenco. Quando `k8s-api` punterà al bilanciatore, il certificato resterà valido.

### Passo 6 — Il nome nei kubeconfig

**Comandi**:

```bash
kubectl config view --minify | grep server
sudo grep server /etc/kubernetes/kubelet.conf
```

**Esito atteso**: `server: https://k8s-api:6443` in entrambi i file.

**Verifica finale**: l'endpoint `k8s-api` compare nella configurazione di kubeadm, nel certificato dell'API server e nei kubeconfig dell'amministratore e del kubelet.

---

# Ripasso in stile esame — Giorno 1

**Durata**: 30 minuti: 20 di lavoro, dalle 16:20, e 10 di correzione.
**Obiettivo**: cinque compiti sul cluster appena costruito, scritti come all'esame: il risultato da ottenere, non i comandi.

Tutti i compiti si svolgono su `k8s-cp`, salvo il compito 4. I file di risposta vanno nella cartella `~/ripasso`, con il nome indicato: un file nel posto sbagliato, all'esame, vale zero.

```bash
mkdir -p ~/ripasso
```

Leggi tutti e cinque i compiti prima di iniziare. Dopo ogni compito esegui il suo controllo. Le soluzioni le mostra il docente nella correzione.

### Compito 1 — Un comando di join

Stampa un comando `kubeadm join` valido per aggiungere un nuovo worker. Il token deve scadere fra due ore, non fra ventiquattro.

**Controllo**: `sudo kubeadm token list` mostra un token con una durata residua di circa due ore.

### Compito 2 — La scadenza del certificato dell'API server

Scrivi nel file `~/ripasso/certificati.txt` la riga che riporta la data di scadenza del certificato dell'API server, e solo quella.

**Controllo**: `cat ~/ripasso/certificati.txt` mostra una sola riga, che inizia con `apiserver` seguito da uno spazio.

### Compito 3 — I nodi del cluster

Scrivi nel file `~/ripasso/nodi.txt`, per ciascun nodo, il nome, l'indirizzo IP interno e la versione del kubelet.

**Controllo**: il file contiene tre nodi, con gli indirizzi `172.16.90.10`, `.11` e `.12`.

### Compito 4 — Il kubelet all'avvio

Verifica che il kubelet sia abilitato all'avvio su tutti e tre i nodi. Se su un nodo non lo è, abilitalo.

**Controllo**: su ogni nodo `systemctl is-enabled kubelet` risponde `enabled`.

### Compito 5 — Il primo Pod

Crea il namespace `ripasso-g1` e, al suo interno, il Pod `prova` con l'immagine `nginx:1.28` e la label `livello=g1`. Scrivi nel file `~/ripasso/nodo-prova.txt` il nome del nodo su cui gira.

**Controllo**: `kubectl get pod prova -n ripasso-g1 --show-labels` mostra il Pod `Running` con la label; il file contiene `k8s-w1` oppure `k8s-w2`.

### Il tuo risultato

| Compito | Completato |
|---|---|
| 1. Un comando di join | ☐ |
| 2. La scadenza del certificato | ☐ |
| 3. I nodi del cluster | ☐ |
| 4. Il kubelet all'avvio | ☐ |
| 5. Il primo Pod | ☐ |

A fine correzione cancella il namespace del ripasso: `kubectl delete namespace ripasso-g1`.

---

# Appendice A — Recupero del cluster

Usala solo se alle 14:45 il cluster dell'esercizio 3.1 non è completo, oppure se il docente ti chiede di reinstallare. Porta i nodi a uno stato pulito ed esegue in sequenza gli esercizi 2.2 e 3.1.

### A.0 Ripartire dallo snapshot iniziale

Il modo più rapido per ripulire un nodo è riportarlo allo snapshot `iniziale` dell'esercizio 2.1. In PowerShell, per esempio per `k8s-w1`:

```powershell
multipass stop k8s-w1
multipass restore k8s-w1.iniziale --destructive
multipass start k8s-w1
```

Il nodo torna com'era appena creato: indirizzo fisso presente, nessuna preparazione. Ripeti su di esso l'esercizio 2.2 dal passo 2, poi lo script della sezione A.2. Se ripristini tutti e tre i nodi, salta la sezione A.1.

### A.1 Ripulire un tentativo precedente

Su ogni nodo su cui è stato eseguito `kubeadm init` o `kubeadm join`:

```bash
sudo kubeadm reset -f
sudo rm -rf /etc/cni/net.d $HOME/.kube
sudo iptables -F && sudo iptables -t nat -F && sudo iptables -t mangle -F && sudo iptables -X
sudo systemctl restart containerd
```

### A.2 Preparare un nodo

Su ogni nodo. Controlla prima che `/etc/hosts` contenga i nodi e `k8s-api` (esercizio 2.2, passo 2). Lo script scrive anche l'indirizzo del nodo per il kubelet. Crea il file `prepara-nodo.sh`, sostituisci `K8S` con la versione del corso e lancialo con `sudo bash prepara-nodo.sh`.

Lo stesso script si usa il quinto giorno, nell'esercizio 16.2, per preparare `k8s-cp2` e `k8s-cp3`.

```bash
#!/bin/bash
set -e
K8S=v1.36

swapoff -a
sed -i '/\sswap\s/ s/^/#/' /etc/fstab

printf "overlay\nbr_netfilter\n" > /etc/modules-load.d/k8s.conf
modprobe overlay
modprobe br_netfilter
cat > /etc/sysctl.d/k8s.conf <<EOF
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sysctl --system > /dev/null

apt-get update -q
apt-get install -y -q containerd apt-transport-https ca-certificates curl gpg
mkdir -p /etc/containerd
containerd config default > /etc/containerd/config.toml
sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
systemctl restart containerd
systemctl enable containerd

mkdir -p -m 755 /etc/apt/keyrings
curl -fsSL https://pkgs.k8s.io/core:/stable:/$K8S/deb/Release.key \
  | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/$K8S/deb/ /" \
  > /etc/apt/sources.list.d/kubernetes.list
apt-get update -q
apt-get install -y -q kubelet kubeadm kubectl
apt-mark hold kubelet kubeadm kubectl
systemctl enable --now kubelet
IP=$(ip -4 -o addr show | awk '/172\.16\.90\./ {split($4, a, "/"); print a[1]}')
echo "KUBELET_EXTRA_ARGS=--node-ip=$IP" > /etc/default/kubelet

printf "runtime-endpoint: unix:///run/containerd/containerd.sock\nimage-endpoint: unix:///run/containerd/containerd.sock\n" > /etc/crictl.yaml

echo "Nodo pronto. SystemdCgroup:"; grep SystemdCgroup /etc/containerd/config.toml
```

### A.3 Inizializzare il control plane

Su `k8s-cp`, come utente normale:

```bash
sudo kubeadm init --control-plane-endpoint k8s-api:6443 --upload-certs \
  --pod-network-cidr=192.168.0.0/16 \
  --apiserver-advertise-address=172.16.90.10 | tee ~/kubeadm-init.log
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/<versione>/manifests/calico.yaml
kubectl -n kube-system set env daemonset/calico-node IP_AUTODETECTION_METHOD=cidr=172.16.90.0/24
sudo kubeadm token create --print-join-command
```

Poi esegui il comando stampato sui due worker, con `sudo`, e riprendi dal passo 7 dell'esercizio 3.1.

---

# Appendice B — Comandi e messaggi ricorrenti

### B.1 Comandi della giornata

| Che cosa vuoi fare | Comando |
|---|---|
| Accendere le macchine al mattino | `multipass start --all`, in PowerShell |
| Vedere le macchine e i loro indirizzi | `multipass list`, in PowerShell |
| Entrare in un nodo | `multipass shell <nodo>`, in PowerShell |
| Riportare un nodo allo stato iniziale | Appendice A.0 |
| Vedere lo stato dei nodi | `kubectl get nodes -o wide` |
| Vedere tutti i Pod del cluster | `kubectl get pods -A` |
| Capire perché un Pod non parte | `kubectl describe pod <nome>` (sezione *Events*) |
| Leggere i log del kubelet | `sudo journalctl -u kubelet --since "10 min ago"` |
| Vedere i container del nodo | `sudo crictl ps -a` |
| Rigenerare il comando di join | `sudo kubeadm token create --print-join-command` |
| Controllare i certificati | `sudo kubeadm certs check-expiration` |
| Leggere la configurazione del cluster | `kubectl -n kube-system get cm kubeadm-config -o yaml` |
| Leggere le rotte dei Pod | `ip route` |

### B.2 Messaggi frequenti

| Messaggio | Che cosa significa | Che cosa controllare |
|---|---|---|
| `[ERROR Swap]` nel preflight | Lo swap è attivo | Esercizio 2.2, passo 3 |
| `waiting for the kubelet to boot up the control plane` che non finisce | Il control plane non parte | `SystemdCgroup` in `config.toml`, poi `crictl ps -a` |
| `localhost:8080 was refused` | kubectl non trova il kubeconfig | `~/.kube/config` |
| Nodo `NotReady` subito dopo init | Manca la rete dei Pod | Installare Calico |
| `lookup k8s-api ... no such host` | Il nodo non risolve l'endpoint | `/etc/hosts`, esercizio 2.2 passo 2 |
| `INTERNAL-IP` del nodo diverso da `172.16.90.x` | Il kubelet usa la scheda sbagliata | `/etc/default/kubelet`, esercizio 3.1 passo 2 |
| `calico-node` 0/1, *BIRD is not ready* | Calico usa la scheda sbagliata | `IP_AUTODETECTION_METHOD`, esercizio 3.1 passo 5 |
| *ERRORE* nello script `crea-macchine.ps1` | Vedi il registro `C:\k8s-lab\crea-macchine.log` | Esercizio 2.1, passo 2 |
| `x509: certificate is valid for ..., not ...` | Il nome usato non è nel certificato | `openssl x509 ... subjectAltName` |

---

# Appendice C — Lo script `crea-macchine.ps1`

Copia l'intero blocco nel Blocco note e salvalo come `C:\k8s-lab\crea-macchine.ps1` (esercizio 2.1, passo 1). Il quinto giorno lo stesso script crea le macchine dell'alta affidabilità, con l'opzione `-Nodi k8s-cp2,k8s-cp3,k8s-lb`.

```powershell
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
```
