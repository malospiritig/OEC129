# Workbook Giorno 5 — Sicurezza, alta affidabilità, esame

Kubernetes for Administrators (CKA) · Corso in 5 giorni · Esercizi 15.1, 16.1, 16.2 · Simulazione d'esame

---

## Come usare questo workbook

Gli esercizi hanno la stessa struttura dei giorni precedenti. Ogni passo indica su quale macchina lavorare, che cosa fai, i comandi, l'esito atteso e, dove serve, che cosa controllare se l'esito non corrisponde. I file completi sono nell'appendice B. Lo script che prepara i nuovi control plane è nell'appendice C. Gli esercizi 16.1 e 16.2 vanno eseguiti in quest'ordine: il 16.1 modifica il manifesto di etcd, e la copia di sicurezza indicata al passo 6 va fatta prima di qualsiasi modifica.

Quando ti blocchi, scrivi in chat il numero dell'esercizio e del passo, per esempio *15.1, passo 3*, e il messaggio di errore.

---

## Prima di iniziare

### Il cluster di ieri

Accendi le macchine. In PowerShell come amministratore:

```powershell
multipass start --all
multipass list
```

Apri una scheda di Windows Terminal per ogni nodo, con `multipass shell k8s-cp`, `multipass shell k8s-w1` e `multipass shell k8s-w2`. Poi rispondi alle cinque domande e controlla le risorse di ieri, su `k8s-cp`:

```bash
kubectl get nodes
kubectl get pods -n kube-system
kubectl get pods,svc -n traefik
kubectl get gatewayclass,gateway -A
```

**Esito atteso**: tre macchine `Running`; tre nodi `Ready`; Traefik `Running` con la porta `30080`; GatewayClass `traefik` accettata.

Se Traefik manca o non è in esecuzione, segui l'appendice A.5 del workbook del Giorno 4: serve nell'esercizio 15.1 e nella simulazione.

### Le macchine dell'alta affidabilità

Le tre macchine nuove, `k8s-cp2`, `k8s-cp3` e `k8s-lb`, le crei all'inizio dell'esercizio 16.1, con lo stesso metodo del Giorno 1. Hanno già un indirizzo fisso nella tabella del Giorno 1:

| Nome del nodo | Ruolo | Indirizzo IP |
|---|---|---|
| `k8s-cp` | Control plane | `172.16.90.10` |
| `k8s-w1` | Worker | `172.16.90.11` |
| `k8s-w2` | Worker, fermo dall'esercizio 16.1 | `172.16.90.12` |
| `k8s-cp2` | Control plane aggiuntivo | `172.16.90.13` |
| `k8s-cp3` | Control plane aggiuntivo | `172.16.90.14` |
| `k8s-lb` | Bilanciatore | `172.16.90.15` |

### Il namespace del giorno

```bash
kubectl create namespace corso-g5
kubectl config set-context --current --namespace=corso-g5
mkdir -p ~/corso/g5 && cd ~/corso/g5
echo $do                      # deve stampare: --dry-run=client -o yaml
```

### Valori comunicati dal docente

| Valore | Dove si usa | Valore del corso |
|---|---|---|
| Versione di etcd del cluster | Esercizio 16.1, passo 1 | ____________ (per esempio `v3.6.5`) |

---

# Esercizio 15.1 — Utenti, permessi, isolamento

**Durata**: 45 minuti, dalle 10:10, in tre parti indipendenti: trentacinque prima della pausa, dieci dopo.
**Obiettivo**: un utente con permessi di sola lettura; un namespace che rifiuta i Pod non conformi; un'applicazione raggiungibile solo dai Pod autorizzati e dal controller.

Tutti i passi si eseguono su `k8s-cp`, nella cartella `~/corso/g5`.

## Parte A — Un utente con certificato

### Passo 1 — Chiave, CSR e certificato

**Comandi**:

```bash
openssl genrsa -out anna.key 2048
openssl req -new -key anna.key -subj "/CN=anna/O=sviluppo" -out anna.csr

cat > csr-anna.yaml <<EOF
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: anna
spec:
  request: $(base64 -w0 anna.csr)
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 86400
  usages: ["client auth"]
EOF

kubectl apply -f csr-anna.yaml
kubectl get csr anna
kubectl certificate approve anna
kubectl get csr anna
kubectl get csr anna -o jsonpath='{.status.certificate}' | base64 -d > anna.crt
openssl x509 -in anna.crt -noout -subject -enddate
```

**Esito atteso**: la CSR passa da `Pending` a `Approved,Issued`. Il certificato ha soggetto `O = sviluppo, CN = anna` e scade fra 24 ore.

### Passo 2 — Il contesto di anna

**Comandi**:

```bash
kubectl config set-credentials anna --client-key=anna.key --client-certificate=anna.crt --embed-certs=true
kubectl config set-context anna --cluster=kubernetes --user=anna --namespace=corso-g5
kubectl --context=anna auth whoami
kubectl --context=anna get pods
```

**Esito atteso**: `auth whoami` mostra `anna` e il gruppo `sviluppo`. `get pods` risponde *Forbidden*.

**Attenzione**: usa sempre l'opzione `--context=anna`. Non eseguire `kubectl config use-context anna`: perderesti i permessi di amministratore. Se l'hai fatto, torna indietro con `kubectl config use-context kubernetes-admin@kubernetes`.

### Passo 3 — Permessi di sola lettura

**Comandi**:

```bash
kubectl create role lettore --verb=get,list,watch --resource=pods,services
kubectl create rolebinding lettore-sviluppo --role=lettore --group=sviluppo

kubectl auth can-i list pods --as=anna --as-group=sviluppo
kubectl auth can-i delete pods --as=anna --as-group=sviluppo
kubectl auth can-i list secrets --as=anna --as-group=sviluppo
kubectl --context=anna get pods
kubectl --context=anna get pods -n kube-system
```

**Esito atteso**: `yes`, `no`, `no`. anna elenca i Pod di `corso-g5` e riceve *Forbidden* su `kube-system`.

## Parte B — Pod Security Admission

### Passo 4 — Un namespace restricted

**Comandi**:

```bash
kubectl create namespace sicuro
kubectl label namespace sicuro pod-security.kubernetes.io/enforce=restricted
kubectl run prova -n sicuro --image=nginx:1.28
```

**Esito atteso**: il Pod viene rifiutato. Il messaggio elenca le violazioni: `allowPrivilegeEscalation`, `capabilities`, `runAsNonRoot`, `seccompProfile`.

Crea `conforme.yaml`, un Pod che rispetta il livello:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: conforme
  namespace: sicuro
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: shell
    image: busybox:1.36
    command: ["sleep", "infinity"]
    securityContext:
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
```

```bash
kubectl apply -f conforme.yaml
kubectl get pod conforme -n sicuro
kubectl exec -n sicuro conforme -- id
```

**Esito atteso**: il Pod è `Running`; `id` mostra `uid=1000`.

## Parte C — NetworkPolicy

### Passo 5 — Un'applicazione aperta, poi chiusa

**Comandi**:

```bash
kubectl create deployment web --image=nginx:1.28
kubectl expose deployment web --port=80
kubectl create ingress web --class=traefik --rule="web.corso.local/*=web:80"

kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- wget -qO- -T 3 web | head -4
curl -s -o /dev/null -w '%{http_code}\n' -H "Host: web.corso.local" http://172.16.90.11:30080
```

**Esito atteso**: entrambe le prove rispondono: la pagina di nginx e il codice `200`.

Crea `nega-tutto.yaml` dall'appendice B.1 e applicalo:

```bash
kubectl apply -f nega-tutto.yaml
kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- wget -qO- -T 3 web
curl -s -o /dev/null -m 5 -w '%{http_code}\n' -H "Host: web.corso.local" http://172.16.90.11:30080
```

**Esito atteso**: `wget` termina con *download timed out*. Anche il controller non raggiunge più l'applicazione: `curl` restituisce `504` o non risponde entro il tempo.

### Passo 6 — Permettere solo ciò che serve

Crea `web-ammessi.yaml` dall'appendice B.1: permette il traffico verso `app=web` dai Pod con `role=frontend` e dal namespace `traefik`, sulla porta 80.

```bash
kubectl apply -f web-ammessi.yaml
kubectl get networkpolicy

kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- wget -qO- -T 3 web
kubectl run prova --rm -it --image=busybox:1.36 --restart=Never --labels=role=frontend -- wget -qO- -T 3 web | head -4
curl -s -o /dev/null -w '%{http_code}\n' -H "Host: web.corso.local" http://172.16.90.11:30080
```

**Esito atteso**: senza label, timeout; con `role=frontend`, la pagina di nginx; dal controller, `200`.

**Annota**: nel file, `namespaceSelector` e `podSelector` sono in due elementi separati dell'elenco `from`. Che cosa cambierebbe se fossero nello stesso elemento? ______________________

**Verifica finale**: anna legge i Pod e non li cancella. Il namespace `sicuro` rifiuta il Pod non conforme. `web` risponde solo ai Pod con `role=frontend` e al controller.

---

# Esercizio 16.1 — Backup e ripristino di etcd

**Durata**: 35 minuti, dalle 11:35.
**Obiettivo**: salvare uno snapshot di etcd, cancellare un oggetto, ripristinare lo snapshot e ritrovare l'oggetto.

Il passo 0 si esegue in PowerShell, tutti gli altri su `k8s-cp`. Esegui i passi nell'ordine e attendi la conferma del docente prima del passo 6.

### Passo 0 — Creare le macchine dell'esercizio 16.2

**Che cosa fai**: liberi la memoria fermando `k8s-w2`, poi crei le tre macchine nuove. La creazione richiede circa dieci minuti: mentre la finestra di PowerShell lavora, prosegui con il passo 1 nella scheda di `k8s-cp`.

Prima, su `k8s-cp`, sposti i Pod di `k8s-w2` sull'altro worker:

```bash
kubectl drain k8s-w2 --ignore-daemonsets --delete-emptydir-data
```

Poi, in PowerShell come amministratore:

```powershell
multipass stop k8s-w2
cd C:\k8s-lab
Get-ChildItem *.ps1 | Unblock-File
powershell -ExecutionPolicy Bypass -File .\crea-macchine-k8s.ps1 -Nodi k8s-cp2,k8s-cp3,k8s-lb
multipass list
```

Lo script `crea-macchine-k8s.ps1` è nella cartella `Script` del materiale del corso: copialo in `C:\k8s-lab` prima di lanciarlo. Usa PowerShell a 64 bit, aperto come amministratore. Lo script crea le macchine con l'indirizzo fisso e prepara `k8s-cp2` e `k8s-cp3` come il passo 3 dell'esercizio 16.2: containerd, kubeadm, kubelet e kubectl. Legge la versione di Kubernetes da `k8s-cp` e installa la stessa sui nodi nuovi. Non esegue il join: lo fai tu al passo 5 dell'esercizio 16.2. Su `k8s-lb` scrive solo i nomi delle macchine: HAProxy lo installi tu al passo 1.

**Esito atteso**: lo script termina con *Macchine pronte* e indica la versione di Kubernetes installata, uguale a quella di `k8s-cp`. `k8s-w2` è `Stopped`; `k8s-cp2`, `k8s-cp3` e `k8s-lb` sono `Running`, con gli indirizzi `172.16.90.13`, `.14` e `.15`.

**Se non corrisponde**:

- Lo script si ferma con *ERRORE*: leggi il messaggio e il registro `C:\k8s-lab\crea-macchine.log`, come nell'esercizio 2.1 del Giorno 1, passo 2.
- Non hai `crea-macchine-k8s.ps1`: usa `crea-macchine.ps1` dell'appendice C del workbook del Giorno 1, con lo stesso elenco di macchine. Crea le macchine senza Kubernetes: in quel caso il passo 3 dell'esercizio 16.2 va eseguito per intero.
- *not enough memory*: chiudi i programmi aperti sulla postazione e rilancia lo script, che crea solo le macchine mancanti.

**Perché conta**: la postazione ha 16 GB di memoria. Sei macchine accese insieme non ci stanno; con `k8s-w2` fermo, il cluster continua a funzionare sul worker `k8s-w1`.

Quando le tre macchine sono pronte, apri una scheda di Windows Terminal per ciascuna: `multipass shell k8s-cp2`, `multipass shell k8s-cp3`, `multipass shell k8s-lb`.

### Passo 1 — etcdctl ed etcdutl

**Che cosa fai**: leggi la versione di etcd del cluster e scarichi i due strumenti nella stessa versione.

```bash
kubectl -n kube-system get pod -l component=etcd -o jsonpath='{.items[0].spec.containers[0].image}{"\n"}'
```

**Esito atteso**: un'immagine del tipo `registry.k8s.io/etcd:3.6.5-0`. La versione è `v3.6.5`.

```bash
ETCD_VER=v3.6.5        # sostituisci con la versione letta sopra
cd /tmp
curl -fsSLO https://github.com/etcd-io/etcd/releases/download/${ETCD_VER}/etcd-${ETCD_VER}-linux-amd64.tar.gz
tar xzf etcd-${ETCD_VER}-linux-amd64.tar.gz
sudo mv etcd-${ETCD_VER}-linux-amd64/etcdctl etcd-${ETCD_VER}-linux-amd64/etcdutl /usr/local/bin/
cd ~/corso/g5
etcdctl version
etcdutl version
```

### Passo 2 — Percorsi e certificati

**Comandi**:

```bash
sudo grep -E 'data-dir|listen-client-urls|cert-file|key-file|trusted-ca-file|- --name|initial-advertise-peer-urls|initial-cluster=' /etc/kubernetes/manifests/etcd.yaml
sudo grep -A3 'name: etcd-data' /etc/kubernetes/manifests/etcd.yaml
```

**Annota** i valori:

| Voce | Valore |
|---|---|
| `--data-dir` | |
| Indirizzo client (`--listen-client-urls`) | |
| `--trusted-ca-file` | |
| `--cert-file` | |
| `--key-file` | |
| hostPath del volume `etcd-data` | |
| `--name` | |
| `--initial-advertise-peer-urls` | |
| `--initial-cluster` | |

### Passo 3 — Lo snapshot

Prima crea il Deployment di controllo, poi salva lo snapshot:

```bash
kubectl create deployment prova-backup --image=nginx:1.28 --replicas=2
kubectl get deployment prova-backup

sudo mkdir -p /var/backups
sudo etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /var/backups/etcd.db

sudo etcdutl snapshot status /var/backups/etcd.db -w table
```

**Esito atteso**: *Snapshot saved at /var/backups/etcd.db*. La tabella di `etcdutl` mostra hash, revisione, numero di chiavi e dimensione.

### Passo 4 — Cancellare il Deployment di controllo

```bash
kubectl delete deployment prova-backup
kubectl get deployment prova-backup
```

**Esito atteso**: *NotFound*.

### Passo 5 — Ripristinare in una directory nuova

**Che cosa fai**: ripristini lo snapshot in una cartella nuova, con il nome del membro e il suo indirizzo per gli altri membri, letti al passo 2.

```bash
IP=<indirizzo di k8s-cp, come in --initial-advertise-peer-urls>
sudo etcdutl snapshot restore /var/backups/etcd.db \
  --data-dir /var/lib/etcd-ripristino \
  --name k8s-cp \
  --initial-cluster k8s-cp=https://$IP:2380 \
  --initial-advertise-peer-urls https://$IP:2380
sudo ls /var/lib/etcd-ripristino
```

**Esito atteso**: la cartella contiene la sottocartella `member`.

**Perché conta**: senza `--name` e senza gli indirizzi, il membro ripristinato si presenta come `default` su `http://localhost:2380`. Il cluster funziona, ma nell'esercizio 16.2 i nuovi control plane non riuscirebbero a unirsi a etcd.

### Passo 6 — Puntare etcd alla nuova directory

**Attendi la conferma del docente.** Prima fai la copia di sicurezza del manifesto, **fuori** dalla cartella dei manifesti:

```bash
sudo cp /etc/kubernetes/manifests/etcd.yaml ~/etcd.yaml.originale
```

Modifica solo il `hostPath` del volume `etcd-data`:

```bash
sudo sed -i 's#path: /var/lib/etcd$#path: /var/lib/etcd-ripristino#' /etc/kubernetes/manifests/etcd.yaml
sudo grep -n '/var/lib/etcd' /etc/kubernetes/manifests/etcd.yaml
```

**Esito atteso**: `--data-dir=/var/lib/etcd` e `mountPath: /var/lib/etcd` restano invariati; solo la riga `path:` del volume diventa `/var/lib/etcd-ripristino`.

Attendi uno o due minuti. Durante l'attesa `kubectl` può rispondere con errori di connessione: è normale.

```bash
sudo crictl ps | grep -E 'etcd|kube-apiserver'
kubectl get nodes
```

**Se l'API non torna entro tre minuti**: rimetti il manifesto originale e attendi di nuovo.

```bash
sudo cp ~/etcd.yaml.originale /etc/kubernetes/manifests/etcd.yaml
```

Poi controlla con `sudo crictl ps -a | grep etcd` e `sudo crictl logs <id>` e chiedi al docente.

### Passo 7 — Verificare

```bash
kubectl get deployment prova-backup
kubectl get pods -l app=prova-backup
kubectl get nodes
kubectl get pods -n kube-system
```

**Esito atteso**: il Deployment `prova-backup` è tornato, con i suoi Pod. `k8s-cp` e `k8s-w1` sono `Ready`; `k8s-w2` è `NotReady,SchedulingDisabled` perché fermo dal passo 0. Componenti di sistema in esecuzione.

**Annota**: gli oggetti creati dopo lo snapshot, per esempio in un altro terminale, ci sono ancora? ______________________

### Passo 8 — Il membro di etcd, prima dell'esercizio 16.2

```bash
sudo etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  member list -w table
```

**Esito atteso**: un membro, `k8s-cp`, `started`, con `PEER ADDRS` uguale a `https://172.16.90.10:2380`. Scrivi il risultato in chat.

**Se non corrisponde**: se `PEER ADDRS` mostra `http://localhost:2380`, il passo 5 è stato eseguito senza le opzioni del membro. Correggi con l'appendice A.4 prima dell'esercizio 16.2.

**Verifica finale**: il Deployment cancellato al passo 4 è di nuovo presente, il cluster funziona e il membro di etcd ha l'indirizzo di `k8s-cp`.

---

---

# Esercizio 16.2 — Tre control plane dietro un bilanciatore

**Durata**: 60 minuti, dalle 12:15: 45 prima del pranzo, 15 dopo.
**Obiettivo**: il nome `k8s-api` punta a un bilanciatore; il cluster ha tre control plane e tre membri di etcd; con `k8s-cp` fermo, il cluster continua a rispondere.

Esegui l'esercizio dopo il 16.1, con le tre macchine create al passo 0 del 16.1. Ogni passo indica la macchina, cioè la scheda di Windows Terminal. I passi 3 e 5 si eseguono in parallelo su `k8s-cp2` e `k8s-cp3`.

### Passo 1 — HAProxy su k8s-lb

**Che cosa fai**: nella scheda di `k8s-lb`, installi il bilanciatore e lo configuri per i tre control plane.

```bash
sudo apt-get update -q && sudo apt-get install -y -q haproxy
sudo vim /etc/haproxy/haproxy.cfg
```

Aggiungi in fondo al file le due sezioni dell'appendice B.2. Poi:

```bash
sudo haproxy -c -f /etc/haproxy/haproxy.cfg
sudo systemctl restart haproxy
sudo ss -ltnp | grep 6443
```

**Esito atteso**: *Configuration file is valid*; HAProxy in ascolto sulla porta 6443.

**Se non corrisponde**: `haproxy -c` indica la riga sbagliata. L'errore più frequente è uno spazio mancante fra l'indirizzo e la parola `check`.

### Passo 2 — k8s-api punta al bilanciatore

**Che cosa fai**: sulle cinque macchine accese (`k8s-cp`, `k8s-w1`, `k8s-cp2`, `k8s-cp3`, `k8s-lb`) riscrivi i nomi del laboratorio, con `k8s-api` che ora punta al bilanciatore. Le macchine nuove non hanno ancora nessun nome: il blocco li scrive tutti, sia in `/etc/hosts` sia nel modello di cloud-init, come nell'esercizio 2.2 del Giorno 1.

```bash
sudo sed -i '/172\.16\.90\./d' /etc/hosts /etc/cloud/templates/hosts.debian.tmpl
cat <<'EOF' | sudo tee -a /etc/hosts /etc/cloud/templates/hosts.debian.tmpl
172.16.90.10  k8s-cp
172.16.90.11  k8s-w1
172.16.90.12  k8s-w2
172.16.90.13  k8s-cp2
172.16.90.14  k8s-cp3
172.16.90.15  k8s-lb
172.16.90.15  k8s-api
EOF
getent hosts k8s-api
```

**Esito atteso**: su ogni macchina, `getent hosts k8s-api` risponde `172.16.90.15`.

`k8s-w2` resta fermo e conserva la riga vecchia, che punta a `k8s-cp`: se lo riaccendi dopo il corso, continua a funzionare.

Poi, su `k8s-cp`:

```bash
getent hosts k8s-api
kubectl get nodes
```

**Esito atteso**: `k8s-api` si risolve in `172.16.90.15`, l'indirizzo di `k8s-lb`; `kubectl get nodes` risponde, ora passando dal bilanciatore.

**Perché conta**: il nome `k8s-api` è scritto nei certificati dell'API server e in tutti i kubeconfig dal primo giorno. Cambiare la riga di `/etc/hosts` basta a spostare tutto il traffico sul bilanciatore.

### Passo 3 — Preparare k8s-cp2 e k8s-cp3

Se hai creato le macchine con `crea-macchine-k8s.ps1`, la preparazione è già fatta: su `k8s-cp2` e su `k8s-cp3` esegui solo il controllo.

```bash
kubeadm version -o short
systemctl is-enabled kubelet
```

Se hai usato `crea-macchine.ps1`, su `k8s-cp2` e su `k8s-cp3` crea `prepara-nodo.sh` copiando l'appendice C, con la versione del corso, e lancialo. Lo script scrive anche l'indirizzo fisso del nodo per il kubelet.

```bash
sudo bash prepara-nodo.sh
kubeadm version -o short
```

**Esito atteso**: *Nodo pronto*, `SystemdCgroup = true`, e la stessa versione di kubeadm di `k8s-cp` (`kubeadm version -o short` su `k8s-cp`).

### Passo 4 — Certificati e comando di join, su k8s-cp

```bash
sudo kubeadm init phase upload-certs --upload-certs
sudo kubeadm token create --print-join-command
```

**Esito atteso**: il primo comando stampa una riga *Using certificate key:* seguita da una chiave lunga. Il secondo stampa un comando `kubeadm join k8s-api:6443 --token ... --discovery-token-ca-cert-hash sha256:...`.

**Annota** la chiave dei certificati: ______________________ È valida due ore.

### Passo 5 — Join come control plane

Su `k8s-cp2` e su `k8s-cp3`, con `sudo`, il comando del passo 4 seguito da tre opzioni: le due del control plane e l'indirizzo fisso del nodo, `172.16.90.13` su `k8s-cp2` e `172.16.90.14` su `k8s-cp3`.

```bash
IP=$(ip -4 -o addr show | awk '/172\.16\.90\./ {split($4, a, "/"); print a[1]}')
echo $IP
sudo kubeadm join k8s-api:6443 --token <token> \
  --discovery-token-ca-cert-hash sha256:<impronta> \
  --control-plane --certificate-key <chiave> \
  --apiserver-advertise-address=$IP
```

**Esito atteso**: dopo uno o due minuti, *This node has joined the cluster and a new control plane instance was created*.

**Se non corrisponde**:

- *error downloading certs* o *secret not found*: la chiave è scaduta. Ripeti il primo comando del passo 4 su `k8s-cp`.
- Il join resta fermo su *etcd* e nei log compare `localhost:2380`: il ripristino del 16.1 è stato fatto senza `--name` e senza gli indirizzi. Appendice A.6.
- Prima di ripetere un join fallito: `sudo kubeadm reset -f` sulla macchina che stava entrando.

**Perché conta**: ogni nodo ha due schede di rete. Senza `--apiserver-advertise-address`, kubeadm userebbe l'indirizzo della prima, che cambia a ogni riavvio della postazione, e il nuovo membro di etcd si annuncerebbe con quell'indirizzo.

### Passo 6 — Verificare

Su `k8s-cp`:

```bash
kubectl get nodes
kubectl get pods -n kube-system -o wide | grep -E 'etcd|apiserver'
sudo etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  member list -w table
```

**Esito atteso**: cinque nodi, tre con il ruolo `control-plane`: quattro `Ready` e `k8s-w2` `NotReady,SchedulingDisabled`, perché fermo. Un Pod `etcd` e un Pod `kube-apiserver` per ogni control plane; tre membri `started`, con gli indirizzi `172.16.90.10`, `.13` e `.14`.

Su `k8s-cp2`, prepara il kubeconfig amministrativo, che ti servirà al passo 7:

```bash
mkdir -p $HOME/.kube
sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
kubectl get nodes
```

### Passo 7 — Il guasto di k8s-cp

**Attendi la conferma del docente.** Su `k8s-cp` fermi il kubelet e tutti i container:

```bash
sudo systemctl stop kubelet
sudo crictl ps -q | xargs -r sudo crictl stop
```

Su `k8s-cp2`:

```bash
kubectl get nodes -w          # interrompi con Ctrl+C quando k8s-cp è NotReady
kubectl create deployment dopo-guasto --image=nginx:1.28 --replicas=2 -n corso-g5
kubectl get pods -n corso-g5 -l app=dopo-guasto -o wide
kubectl get lease -n kube-system kube-scheduler kube-controller-manager
```

**Esito atteso**: `kubectl` risponde; `k8s-cp` diventa `NotReady` dopo circa 40 secondi; il Deployment nuovo ha due Pod `Running`; i Lease dello scheduler e del controller manager indicano come titolare un altro control plane.

**Annota**: che cosa succederebbe fermando anche `k8s-cp2`? ______________________

Ora riavvia `k8s-cp`. Su `k8s-cp`:

```bash
sudo systemctl start kubelet
```

Dopo uno o due minuti, su qualsiasi control plane:

```bash
kubectl get nodes
```

**Esito atteso**: cinque nodi `Ready`.

**Verifica finale**: tre control plane `Ready` e tre membri di etcd; con `k8s-cp` fermo, `kubectl` ha risposto e il Deployment `dopo-guasto` è partito.

---

# Simulazione d'esame

**Durata**: 135 minuti: 10 di istruzioni, dalle 14:20; 90 di prova, dalle 14:30 alle 16:00; pausa; 35 di correzione, dalle 16:15.
**Obiettivo**: dodici compiti alle condizioni dell'esame CKA, poi il calcolo del punteggio per dominio.

### Le regole

- I compiti valgono da 4 a 13 punti, per un totale di 100. La soglia di superamento, come all'esame, è **66**.
- Puoi consultare solo la documentazione ufficiale: `kubernetes.io/docs`, `kubernetes.io/blog`, `helm.sh/docs`. Il workbook resta aperto solo in questa sezione; appunti e soluzioni restano chiusi.
- Il docente non risponde a domande sui compiti. Interviene solo per problemi dell'ambiente: una macchina ferma, un nodo che non risponde per cause estranee ai compiti.
- Un compito vale i suoi punti solo se il suo **controllo** riesce. Un compito a metà vale zero.
- Leggi tutti i compiti prima di iniziare. Risolvi prima quelli brevi, poi quelli pesanti. Negli ultimi dieci minuti ricontrolla nomi e namespace.

### Prima di iniziare

Il cluster è quello dell'esercizio 16.2: tre control plane, il worker `k8s-w1` acceso, `k8s-w2` fermo. Su `k8s-cp`, prepara la shell come all'esame:

```bash
alias k=kubectl
source <(kubectl completion bash)
complete -o default -F __start_kubectl k
export do="--dry-run=client -o yaml"
export now="--force --grace-period=0"
mkdir -p ~/esame && cd ~/esame
```

Il docente condivide il file `prepara-simulazione.yaml`. Salvalo in `~/esame` e applicalo **senza leggerlo**: contiene le cause dei guasti dei compiti 9 e 10.

```bash
kubectl apply -f prepara-simulazione.yaml
kubectl get ns esame esame-guasti
```

**Esito atteso**: i namespace `esame` ed `esame-guasti` esistono.

### Compito 1 — 4 punti

Nel namespace `esame`, crea il Pod `primo` con l'immagine `nginx:1.28` e la label `livello=base`.

**Controllo**: `kubectl get pod primo -n esame --show-labels` mostra il Pod `Running` con `livello=base`.

### Compito 2 — 7 punti

Nel namespace `esame`, crea il Deployment `web` con l'immagine `nginx:1.27` e 3 repliche. Aggiornalo all'immagine `nginx:1.28` e attendi la fine dell'aggiornamento. Poi riportalo alla revisione precedente.

**Controllo**: `kubectl get deploy web -n esame -o wide` mostra `nginx:1.27` e 3 repliche pronte; `kubectl rollout history deploy/web -n esame` mostra tre revisioni.

### Compito 3 — 6 punti

Nel namespace `esame`, esponi il Deployment `web` con un Service `web` di tipo ClusterIP sulla porta 80. Verifica la risposta da un Pod temporaneo con l'immagine `busybox:1.36`, usando il nome DNS completo del Service.

**Controllo**: `wget -qO- http://web.esame.svc.cluster.local` dal Pod temporaneo restituisce la pagina di nginx.

### Compito 4 — 8 punti

Nel namespace `esame`, crea il ServiceAccount `revisore`. Deve poter leggere i Pod del namespace (verbi `get`, `list`, `watch`) e non deve poter fare nient'altro.

**Controllo**: `kubectl auth can-i list pods -n esame --as=system:serviceaccount:esame:revisore` risponde `yes`; lo stesso comando con `delete pods` e con `list secrets` risponde `no`.

### Compito 5 — 8 punti

Nel namespace `esame`, crea la PersistentVolumeClaim `dati` da 200 MiB, con la StorageClass `local-path`. Crea il Pod `archivio`, con l'immagine `busybox:1.36`, che monta la PVC nella cartella `/dati`, scrive la data corrente nel file `/dati/ora.txt` e poi resta in esecuzione.

**Controllo**: `kubectl get pvc dati -n esame` mostra `Bound`; `kubectl exec archivio -n esame -- cat /dati/ora.txt` mostra una data.

### Compito 6 — 7 punti

Nel namespace `esame`, crea la ConfigMap `impostazioni` con la chiave `MODO=esame` e il Secret `credenziali` con la chiave `PASSWORD=Corso2026`. Crea il Pod `config`, con l'immagine `busybox:1.36`, che riceve tutte le chiavi di entrambi come variabili d'ambiente e le stampa con il comando `env`, poi resta in esecuzione.

**Controllo**: `kubectl logs config -n esame | grep -E 'MODO|PASSWORD'` mostra le due variabili.

### Compito 7 — 10 punti

Nel namespace `esame`, crea la NetworkPolicy `solo-client`. I Pod del Deployment `web` devono accettare traffico in ingresso sulla porta TCP 80 solo dai Pod dello stesso namespace con la label `ruolo=client`. Il resto del traffico in ingresso verso `web` è rifiutato.

**Controllo**: da un Pod temporaneo con la label `ruolo=client`, `wget -qO- -T 3 http://web` risponde; da un Pod temporaneo senza label la richiesta va in timeout.

### Compito 8 — 7 punti

Nel namespace `esame`, crea il Pod `sonda` con l'immagine `nginx:1.28`. Il Pod deve essere eseguito sul nodo `k8s-cp2`, e solo su quello. Non modificare il nodo.

**Controllo**: `kubectl get pod sonda -n esame -o wide` mostra `Running` sul nodo `k8s-cp2`.

### Compito 9 — 10 punti

Nel namespace `esame-guasti`, il Deployment `catalogo` non ha Pod pronti. Trova le cause e correggile. Il Deployment deve avere due Pod `Running` con l'immagine `nginx:1.28-alpine`.

**Controllo**: `kubectl get deploy catalogo -n esame-guasti` mostra `2/2`.

### Compito 10 — 10 punti

Nel namespace `esame-guasti`, il Service `ordini` non risponde, anche se i Pod del Deployment `ordini` sono in esecuzione. Correggi il Service, senza modificare il Deployment.

**Controllo**: `kubectl get endpointslices -n esame-guasti -l kubernetes.io/service-name=ordini` mostra due indirizzi; da un Pod temporaneo `wget -qO- http://ordini.esame-guasti` restituisce la pagina di nginx.

### Compito 11 — 13 punti

Su `k8s-cp`, salva uno snapshot di etcd nel file `/var/lib/etcd-backup/esame.db`. Poi verifica che lo snapshot sia integro.

**Controllo**: `sudo etcdutl snapshot status /var/lib/etcd-backup/esame.db -w table` mostra hash, revisione e numero di chiavi.

### Compito 12 — 10 punti

Nel namespace `esame`, rendi raggiungibile dall'esterno il Pod `primo` del compito 1: un Service `primo` sulla porta 80 e un Ingress `primo`, della classe `traefik`, per l'host `primo.esame.local`.

**Controllo**: `curl -s -H "Host: primo.esame.local" http://172.16.90.11:30080` restituisce la pagina di nginx.

### Il tuo punteggio

Durante la correzione segna i compiti il cui controllo è riuscito, poi somma i punti per dominio.

| Dominio d'esame | Compiti (punti) | Punti massimi | I tuoi punti |
|---|---|---|---|
| Architettura e installazione | 4 (8), 11 (13) | 21 | |
| Carichi di lavoro e scheduling | 1 (4), 2 (7), 6 (7), 8 (7) | 25 | |
| Servizi e rete | 3 (6), 7 (10), 12 (10) | 26 | |
| Archiviazione | 5 (8) | 8 | |
| Troubleshooting | 9 (10), 10 (10) | 20 | |
| **Totale** | | **100** | |

Dove sei sotto i due terzi dei punti di un dominio, ripeti a tempo gli esercizi dei moduli indicati nella slide della correzione.

---

# Appendice A — Recupero

### A.1 Un nodo NotReady

Le cinque domande sul nodo, poi:

```bash
systemctl is-active containerd kubelet
systemctl is-enabled kubelet
sudo journalctl -u kubelet --since "10 min ago" | tail -20
```

Se il kubelet è fermo o disabilitato: `sudo systemctl enable --now kubelet`.

### A.2 Tornare al contesto amministrativo

```bash
kubectl config get-contexts
kubectl config use-context kubernetes-admin@kubernetes
```

### A.3 etcd non riparte dopo il ripristino

```bash
sudo cp ~/etcd.yaml.originale /etc/kubernetes/manifests/etcd.yaml
sudo crictl ps -a | grep etcd
```

Il cluster torna allo stato precedente al passo 6, con la cartella dei dati originale.

---

### A.4 Il join di un control plane si ferma su etcd

Causa: il membro di etcd di `k8s-cp` si presenta su `http://localhost:2380`, perché il ripristino è stato fatto senza `--name` e senza gli indirizzi. Controlla su `k8s-cp`:

```bash
sudo etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key \
  member list -w table
```

Se la colonna `PEER ADDRS` mostra `http://localhost:2380`, correggi l'indirizzo del membro con il suo ID:

```bash
sudo etcdctl <stesse opzioni> member update <ID> --peer-urls=https://172.16.90.10:2380
```

Poi, sulla macchina il cui join è fallito: `sudo kubeadm reset -f`, e se nella lista dei membri è comparso un membro nuovo non avviato, rimuovilo con `etcdctl ... member remove <ID>`. Ripeti il passo 4 e il passo 5 dell'esercizio 16.2.

### A.5 kubectl non risponde dopo il passo 2 dell'esercizio 16.2

```bash
getent hosts k8s-api
nc -vz k8s-api 6443
multipass exec k8s-lb -- systemctl status haproxy --no-pager    # in PowerShell
```

Se il nome non punta a `k8s-lb`, correggi `/etc/hosts`. Se la porta non risponde, controlla la configurazione di HAProxy con `sudo haproxy -c -f /etc/haproxy/haproxy.cfg`. Per tornare provvisoriamente al primo control plane, rimetti in `/etc/hosts` la riga `k8s-api` con l'indirizzo di `k8s-cp`, `172.16.90.10`.

---

---

# Appendice B — File completi

### B.1 NetworkPolicy (esercizio 15.1)

`nega-tutto.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: nega-tutto
spec:
  podSelector: {}
  policyTypes: [Ingress]
```

`web-ammessi.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: web-ammessi
spec:
  podSelector:
    matchLabels:
      app: web
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels:
          role: frontend
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: traefik
    ports:
    - protocol: TCP
      port: 80
```

### B.2 `haproxy.cfg` (esercizio 16.2, passo 1)

Da aggiungere in fondo a `/etc/haproxy/haproxy.cfg` su `k8s-lb`:

```text
frontend k8s-api
  bind *:6443
  mode tcp
  option tcplog
  timeout client 1h
  default_backend control-plane

backend control-plane
  mode tcp
  balance roundrobin
  option tcp-check
  timeout server 1h
  server k8s-cp  172.16.90.10:6443 check
  server k8s-cp2 172.16.90.13:6443 check
  server k8s-cp3 172.16.90.14:6443 check
```

I due `timeout` a un'ora evitano che le connessioni lunghe dei client, come le osservazioni con `-w`, vengano chiuse dopo i cinquanta secondi predefiniti.

---

---

# Appendice C — Preparare un nodo (esercizio 16.2, passo 3)

Lo stesso script dell'appendice A del workbook del Giorno 1. Esegue in un solo comando i prerequisiti degli esercizi 2.2 e 3.1: swap, moduli del kernel, parametri di rete, containerd, kubeadm, kubelet e kubectl, con l'indirizzo fisso del nodo per il kubelet. Sostituisci `K8S` con la versione minore del corso, la stessa di `k8s-cp`.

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

echo "Nodo pronto, indirizzo $IP. SystemdCgroup:"; grep SystemdCgroup /etc/containerd/config.toml
```

# Appendice D — Comandi e messaggi ricorrenti

### D.1 Comandi della giornata

| Che cosa vuoi fare | Comando |
|---|---|
| Verificare un permesso | `kubectl auth can-i <verbo> <risorsa> --as=<utente>` |
| Snapshot di etcd | `etcdctl ... snapshot save`, `etcdutl snapshot status` |
| Membri di etcd | `etcdctl ... member list -w table` |
| Certificati per un nuovo control plane | `sudo kubeadm init phase upload-certs --upload-certs` |
| Comando di join | `sudo kubeadm token create --print-join-command` |
| Configurazione del bilanciatore | `sudo haproxy -c -f /etc/haproxy/haproxy.cfg` |
| Creare un Ingress senza YAML | `kubectl create ingress <nome> --class=traefik --rule="<host>/*=<svc>:<porta>"` |

### D.2 Messaggi frequenti

| Messaggio | Che cosa significa | Che cosa controllare |
|---|---|---|
| `Forbidden` | Autenticato, non autorizzato | RoleBinding, `auth can-i` |
| `violates PodSecurity "restricted"` | Pod non conforme al livello | `securityContext` del Pod |
| `download timed out` | Traffico scartato da una NetworkPolicy | Selettori della policy |
| `error downloading certs` | Chiave dei certificati scaduta | Ripetere `upload-certs` |
| `localhost:2380` nei log del join | Membro di etcd ripristinato senza indirizzi | Appendice A.4 |
| `connection refused` su 6443 | API server fermo | `crictl ps -a`, manifesti statici |
