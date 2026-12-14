# Workbook Giorno 2 — Architettura, API e oggetti

Kubernetes for Administrators (CKA) · Corso in 5 giorni · Esercizi 4.1, 5.1, 6.1, 7.1

---

## Come usare questo workbook

Gli esercizi hanno la stessa struttura dei giorni precedenti. Ogni passo indica su quale macchina lavorare, che cosa fai, i comandi, l'esito atteso e, dove serve, che cosa controllare se l'esito non corrisponde. Da oggi i file YAML li scrivi tu, partendo da un comando che li genera: la versione completa di ogni file è nell'appendice B, solo per il confronto finale.

Quando ti blocchi, scrivi in chat il numero dell'esercizio e del passo, per esempio *6.1, passo 3*, e il messaggio di errore.

---

## Prima di iniziare

### Accendere le macchine

In PowerShell come amministratore:

```powershell
multipass start --all
multipass list
```

Tutte le macchine devono essere `Running`. Poi apri una scheda di Windows Terminal per ogni nodo: `multipass shell k8s-cp`, `multipass shell k8s-w1`, `multipass shell k8s-w2`. Il cluster torna pronto dopo uno o due minuti.

### Il cluster di ieri

Riparti dal cluster costruito nel Giorno 1. Controllalo dal basso verso l'alto, fermandoti alla prima risposta negativa:

| Controllo | Come rispondi |
|---|---|
| 1. Macchine accese? | `multipass list`, in PowerShell |
| 2. Nodi raggiungibili? | `nc -zv k8s-api 6443` da un worker |
| 3. Kubelet attivo? | `systemctl is-active kubelet` e `systemctl is-enabled kubelet` su ogni nodo |
| 4. Nodi Ready? | `kubectl get nodes` |
| 5. Componenti sani? | `kubectl get pods -n kube-system` |

Nel modulo 4 questi cinque controlli diventano le *cinque domande a un cluster*.

Se un nodo è `NotReady`, segui l'appendice A.1. Se il cluster non risponde, oppure se nell'esercizio 3.2 hai scoperto che non ha l'endpoint `k8s-api`, reinstallalo adesso con kubeadm seguendo l'appendice A del workbook del Giorno 1: si riparte dallo snapshot `iniziale` delle macchine (A.0), seguito dal docente.

### La cartella di lavoro

```bash
echo $do                      # deve stampare: --dry-run=client -o yaml
mkdir -p ~/corso/g2 && cd ~/corso/g2
```

Se `$do` è vuota, aggiungila al file `~/.bashrc`:

```bash
echo 'export do="--dry-run=client -o yaml"' >> ~/.bashrc
source ~/.bashrc
```

---

# Esercizio 4.1 — Esplorare componenti e rete

**Durata**: 35 minuti, dalle 10:05.
**Obiettivo**: riconoscere ogni componente del cluster e il meccanismo che lo fa girare, e seguire la rete fra due Pod.

### Passo 1 — I manifesti statici

**Su quale macchina**: `k8s-cp`.

**Che cosa fai**: elenchi i manifesti statici e leggi nella definizione dell'API server la porta e i certificati.

**Comandi**:

```bash
ls /etc/kubernetes/manifests
sudo grep -E 'secure-port|advertise-address|etcd-servers|tls-cert-file|client-ca-file' \
  /etc/kubernetes/manifests/kube-apiserver.yaml
```

**Esito atteso**: quattro file (`etcd`, `kube-apiserver`, `kube-controller-manager`, `kube-scheduler`). Nell'API server: porta 6443, `--etcd-servers=https://127.0.0.1:2379`, certificati in `/etc/kubernetes/pki`.

**Annota**: su quale indirizzo l'API server raggiunge etcd? ______________________

### Passo 2 — Il kubelet

**Su quale macchina**: `k8s-cp`.

**Comandi**:

```bash
systemctl is-active kubelet
systemctl is-enabled kubelet
sudo grep -E 'cgroupDriver|staticPodPath|clusterDNS' -A1 /var/lib/kubelet/config.yaml
sudo journalctl -u kubelet --since "10 min ago" | tail -5
```

**Esito atteso**: `active` ed `enabled`; `cgroupDriver: systemd`; `staticPodPath: /etc/kubernetes/manifests`; l'indirizzo del DNS del cluster, di solito `10.96.0.10`.

**Annota**: perché il kubelet non compare in `kubectl get pods -A`? ______________________

### Passo 3 — I container visti dal runtime

**Su quale macchina**: `k8s-cp`, poi `k8s-w1`.

**Comandi**:

```bash
sudo crictl ps
kubectl get pods -A -o wide | grep k8s-cp     # solo sul control plane
```

**Esito atteso**: sul control plane `crictl` mostra i container dei componenti del control plane, di Calico, di kube-proxy e di CoreDNS. Sul worker mostra solo `calico-node`, `kube-proxy` ed eventuali Pod applicativi.

**Se non corrisponde**: `crictl` stampa un avviso sull'endpoint del runtime: manca il file `/etc/crictl.yaml` del passo 2 dell'esercizio 3.1.

### Passo 4 — Un Pod statico che ricompare

**Su quale macchina**: `k8s-cp`.

**Che cosa fai**: cancelli con `kubectl` il Pod dello scheduler e osservi che ricompare. Non c'è alcun rischio: è una copia.

**Comandi**:

```bash
kubectl get pods -n kube-system | grep scheduler
kubectl delete pod -n kube-system kube-scheduler-k8s-cp
kubectl get pods -n kube-system | grep scheduler
```

**Esito atteso**: il Pod ricompare dopo pochi secondi, con un'età molto bassa nella colonna `AGE`.

**Perché conta**: i componenti del control plane si modificano modificando il file nella cartella dei manifesti, non con `kubectl`. È la tecnica di molti compiti d'esame.

### Passo 5 — DaemonSet e Deployment di sistema

**Su quale macchina**: `k8s-cp`.

**Comandi**:

```bash
kubectl get daemonsets -n kube-system
kubectl get deployments -n kube-system
```

**Esito atteso**: `calico-node` e `kube-proxy` come DaemonSet; `coredns` e `calico-kube-controllers` come Deployment.

### Passo 6 — La rete fra due Pod

**Su quale macchina**: `k8s-cp`, poi `k8s-w1`.

**Che cosa fai**: crei due Pod su due worker diversi, leggi i loro indirizzi e verifichi che si raggiungano senza traduzione. Poi guardi le rotte che Calico ha scritto sul nodo.

**Comandi**:

```bash
kubectl run uno --image=busybox:1.36 \
  --overrides='{"spec":{"nodeName":"k8s-w1"}}' -- sleep 3600
kubectl run due --image=busybox:1.36 \
  --overrides='{"spec":{"nodeName":"k8s-w2"}}' -- sleep 3600
kubectl get pods -o wide

kubectl exec uno -- ping -c2 <IP del Pod due>
```

Su `k8s-w1`:

```bash
ip route | grep -E 'cali|tunl|vxlan'
ip -br link | grep cali
```

**Esito atteso**: i due Pod hanno indirizzi della rete `192.168.0.0/16`, su blocchi diversi; il ping risponde. Su `k8s-w1` c'è una rotta verso il blocco di `k8s-w2` e un'interfaccia `cali...` per il Pod `uno`.

**Annota**: la rotta verso l'altro nodo passa per un tunnel (`tunl0` o `vxlan.calico`) o direttamente per l'interfaccia della macchina? ______________________

Al termine cancella i due Pod:

```bash
kubectl delete pod uno due
```

### Passo 7 — Le cinque domande

**Che cosa fai**: rispondi alle cinque domande sul tuo cluster, nell'ordine, e annota il comando usato.

| Domanda | Comando | Risposta |
|---|---|---|
| 1. Le macchine sono accese? | `multipass list`, dalla scheda di PowerShell | |
| 2. I nodi si vedono fra loro? | `nc -zv k8s-api 6443` da un worker | |
| 3. Il kubelet è attivo e abilitato? | | |
| 4. I nodi sono Ready? | | |
| 5. I componenti sono sani? | | |

**Verifica finale**: completa la tabella.

| Componente | Servizio di systemd, Pod statico o Pod gestito? |
|---|---|
| containerd | |
| kubelet | |
| etcd | |
| kube-apiserver | |
| kube-proxy | |
| coredns | |
| calico-node | |

---

# Esercizio 5.1 — kubectl, curl e l'API

**Durata**: 45 minuti. Il docente esegue in condivisione i passi 1 e 2: guarda, poi ripeti dall'inizio.
**Obiettivo**: creare un Pod da un manifesto generato e osservare la stessa risorsa con kubectl e con curl.

Tutti i passi si eseguono su `k8s-cp`.

### Passo 1 — Generare il manifesto di un Pod

**Che cosa fai**: chiedi a kubectl di preparare il manifesto senza creare il Pod.

**Comandi**:

```bash
cd ~/corso/g2
kubectl run web --image=nginx:1.27 --dry-run=client -o yaml > pod-web.yaml
cat pod-web.yaml
```

**Esito atteso**: un file con `apiVersion: v1`, `kind: Pod`, una sezione `metadata` con la label `run: web`, una sezione `spec` con un container. Contiene anche campi vuoti, come `resources: {}` e `status: {}`.

### Passo 2 — Aggiungere una label e un'annotation, poi applicare

**Che cosa fai**: modifichi il file con l'editor. Nella sezione `metadata`:

- cambia la label da `run: web` a `app: web`;
- aggiungi, allo stesso livello di `labels`, una sezione `annotations` con una voce `corso/nota` e un testo a tua scelta fra virgolette;
- togli le righe `resources: {}` e `status: {}`, che non servono.

Rispetta i rientri: `labels` e `annotations` sono a due spazi da `metadata`, le loro voci a quattro.

**Comandi**:

```bash
vim pod-web.yaml
kubectl apply -f pod-web.yaml
kubectl get pod web --show-labels
kubectl get pod web -o jsonpath='{.metadata.annotations.corso/nota}'; echo
```

**Esito atteso**: il Pod è **Running**, con la label `app=web`, e il secondo comando stampa il testo della tua annotation.

**Se non corrisponde**:

- *error parsing pod-web.yaml*: c'è una tabulazione o un rientro sbagliato. Confronta con l'appendice B.1.
- Il comando `jsonpath` non stampa nulla: il nome della chiave nel file non è `corso/nota`.

### Passo 3 — Osservare la richiesta

**Comandi**:

```bash
kubectl get pod web -v=6 2>&1 | grep -E 'Config loaded|GET'
```

**Esito atteso**: due righe. La prima indica il file kubeconfig letto. La seconda mostra una richiesta `GET` verso `https://k8s-api:6443/api/v1/namespaces/default/pods/web` con risposta `200 OK`.

**Annota**: il percorso della richiesta. ______________________

### Passo 4 — Interrogare l'API attraverso il proxy

**Comandi**:

```bash
kubectl proxy --port=8001 &
sleep 2
curl -s localhost:8001/api/v1/namespaces/default/pods/web | head -20
curl -s localhost:8001/apis/apps/v1 | grep '"name"' | head
kill %1
```

**Esito atteso**: il primo `curl` restituisce l'oggetto Pod in JSON, lo stesso che kubectl trasforma in tabella. Il secondo elenca le risorse del gruppo `apps`: `deployments`, `daemonsets`, `replicasets`, `statefulsets`.

### Passo 5 — Interrogare l'API con un token

**Che cosa fai**: ti presenti all'API server come il ServiceAccount `default`, senza kubectl e senza proxy.

**Comandi**:

```bash
TOKEN=$(kubectl create token default)
APISERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
echo $APISERVER

curl -s --cacert /etc/kubernetes/pki/ca.crt \
  -H "Authorization: Bearer $TOKEN" \
  $APISERVER/api/v1/namespaces/default/pods
```

**Esito atteso**: un oggetto JSON con `"reason": "Forbidden"` e `"code": 403`. Il messaggio nomina l'identità `system:serviceaccount:default:default`.

**Se non corrisponde**:

- `"code": 401`: il token non è valido. Ripeti il primo comando e controlla che `$TOKEN` non sia vuoto.
- *SSL certificate problem*: manca l'opzione `--cacert`.

**Perché conta**: 403 significa che l'autenticazione è riuscita e l'autorizzazione no. Il cluster sa chi sei, ma non ti permette di leggere i Pod. Nell'esercizio 6.1 rendi possibile la stessa chiamata.

Lascia aperto questo terminale, o annota i comandi: li riusi nell'esercizio 6.1.

### Passo 6 — Gruppi e abbreviazioni

**Comandi**:

```bash
kubectl api-resources | grep -E '^NAME|^deployments|^cronjobs|^networkpolicies'
```

**Annota** gruppo e abbreviazione:

| Risorsa | Abbreviazione | Gruppo/versione (APIVERSION) | Ha namespace? |
|---|---|---|---|
| deployments | | | |
| cronjobs | | | |
| networkpolicies | | | |

### Passo 7 — Cercare un campo con kubectl explain

**Che cosa fai**: trovi dove si dichiara il limite di memoria di un container, senza usare la documentazione.

**Comandi**:

```bash
kubectl explain pod.spec.containers.resources
kubectl explain pod.spec.containers.resources.limits
kubectl explain pod.spec --recursive | grep -n tolerations
```

**Annota** il percorso completo del limite di memoria: ______________________

### Passo 8 — Lo schema OpenAPI

**Che cosa fai**: leggi direttamente lo schema che `kubectl explain` usa, e trovi i campi obbligatori di un Deployment.

**Comandi**:

```bash
kubectl get --raw /openapi/v3 | jq '.paths | keys' | head -20

S=io.k8s.api.apps.v1.DeploymentSpec
kubectl get --raw /openapi/v3/apis/apps/v1 \
  | jq ".components.schemas[\"$S\"].required"

kubectl explain deployment.spec | grep -- '-required-'
```

**Esito atteso**: il primo comando elenca percorsi come `api/v1` e `apis/apps/v1`. Il secondo stampa `[ "selector", "template" ]`. Il terzo indica gli stessi due campi come obbligatori.

**Se non corrisponde**: *jq: command not found*. Installalo con `sudo apt-get install -y jq`.

**Annota**: quale dei due strumenti useresti all'esame? ______________________

**Verifica finale**: il Pod `web` è Running. Sai spiegare perché la chiamata del passo 5 risponde 403 e non 401, e sai dove `kubectl explain` prende i dati.

---

# Esercizio 6.1 — Oggetti core e RBAC

**Durata**: 40 minuti. Il passo 4 è facoltativo se il tempo stringe.
**Obiettivo**: un namespace governato da una quota, un CronJob, un ServiceAccount con permessi di sola lettura.

Tutti i passi si eseguono su `k8s-cp`, nella cartella `~/corso/g2`.

### Passo 1 — Un namespace con una quota

**Comandi**:

```bash
kubectl create namespace web
kubectl create quota quota-web --hard=pods=3 -n web
kubectl describe quota quota-web -n web
```

**Esito atteso**: la quota mostra `pods  0  3`, cioè zero usati su tre consentiti.

### Passo 2 — Superare la quota

**Che cosa fai**: crei un Deployment da quattro repliche nel namespace limitato a tre Pod, e cerchi dove si legge il rifiuto.

**Comandi**:

```bash
kubectl create deployment web --image=nginx:1.27 --replicas=4 -n web
kubectl get deployment web -n web
kubectl describe replicaset -n web | grep -A3 Events
kubectl describe quota quota-web -n web
```

**Esito atteso**: il Deployment mostra `READY 3/4`. Negli eventi del ReplicaSet compare *exceeded quota: quota-web*. La quota mostra `pods  3  3`.

**Perché conta**: `kubectl create` non ha restituito errori. Il rifiuto riguarda il quarto Pod, creato dal controller, e si legge solo negli eventi del ReplicaSet.

### Passo 3 — Un LimitRange

**Che cosa fai**: scrivi un LimitRange che assegna valori predefiniti di CPU e memoria a ogni container del namespace che non li dichiara. Non esiste un comando che lo generi: lo scrivi tu.

Crea il file `limitrange.yaml` con questa struttura:

- `apiVersion: v1` e `kind: LimitRange`;
- in `metadata`, il nome `limiti-web` e il namespace `web`;
- in `spec`, un elenco `limits` con un solo elemento, che ha:
  - `type: Container`;
  - `default`, cioè il limite predefinito: `cpu: 200m` e `memory: 128Mi`;
  - `defaultRequest`, cioè la richiesta predefinita: `cpu: 100m` e `memory: 64Mi`.

Usa `kubectl explain limitrange.spec.limits` per controllare i nomi dei campi.

**Comandi**:

```bash
vim limitrange.yaml
kubectl apply -f limitrange.yaml
kubectl describe limitrange limiti-web -n web
```

**Esito atteso**: la descrizione mostra una riga `Container` per `cpu` e una per `memory`, con le colonne *Default Request* e *Default Limit* compilate.

**Se non corrisponde**: confronta con l'appendice B.2.

### Passo 4 — Un CronJob, avviato subito

**Che cosa fai**: generi un CronJob che stampa la data alle 2:30 di ogni notte, e lo avvii subito senza attendere l'orario. Prima liberi un posto nella quota: i tre Pod del Deployment la occupano tutta, e anche il Pod del Job conta.

**Comandi**:

```bash
kubectl scale deployment web -n web --replicas=2

kubectl create cronjob backup --image=busybox:1.36 \
  --schedule="30 2 * * *" -n web $do -- sh -c date > cronjob-backup.yaml
cat cronjob-backup.yaml
kubectl apply -f cronjob-backup.yaml

kubectl create job backup-manuale --from=cronjob/backup -n web
kubectl get jobs,pods -n web
kubectl logs -n web job/backup-manuale
```

**Esito atteso**: il Job termina con `COMPLETIONS 1/1` e il log mostra la data.

**Se non corrisponde**: il Job non crea alcun Pod. La quota è piena: controlla con `kubectl describe quota quota-web -n web` e verifica di aver ridotto il Deployment a due repliche.

**Annota**: in quale sezione del file si trova `restartPolicy`, e con quale valore? ______________________

### Passo 5 — Un ServiceAccount di sola lettura

**Che cosa fai**: crei un'identità per un'applicazione, un ruolo che permette solo di leggere i Pod e il binding che li collega. Prima di creare il binding verifichi che il permesso manchi.

**Comandi**:

```bash
kubectl create serviceaccount lettore -n web

kubectl auth can-i list pods -n web --as=system:serviceaccount:web:lettore
# no

kubectl create role leggi-pod -n web --verb=get,list,watch --resource=pods $do > role.yaml
cat role.yaml
kubectl apply -f role.yaml

kubectl create rolebinding lettore-pod -n web \
  --role=leggi-pod --serviceaccount=web:lettore $do > rolebinding.yaml
cat rolebinding.yaml
kubectl apply -f rolebinding.yaml
```

**Leggi i due file**: nel Role trova `apiGroups`, `resources` e `verbs`. Nel RoleBinding trova `roleRef` e `subjects`. Che cosa indica la stringa vuota `""` in `apiGroups`? ______________________

### Passo 6 — Verificare i permessi

**Comandi**:

```bash
kubectl auth can-i list pods   -n web     --as=system:serviceaccount:web:lettore
kubectl auth can-i delete pods -n web     --as=system:serviceaccount:web:lettore
kubectl auth can-i list pods   -n default --as=system:serviceaccount:web:lettore
kubectl auth can-i --list -n web --as=system:serviceaccount:web:lettore
```

**Esito atteso**: `yes`, `no`, `no`. L'ultimo comando elenca i verbi `get list watch` sui `pods`.

**Perché conta**: il terzo `no` mostra che il permesso vale solo nel namespace del binding.

### Passo 7 — La chiamata dell'esercizio 5.1, di nuovo

**Che cosa fai**: ripeti la chiamata con curl del passo 5 dell'esercizio 5.1, questa volta con il token del nuovo ServiceAccount e nel namespace `web`.

**Comandi**:

```bash
TOKEN=$(kubectl create token lettore -n web)
APISERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')

curl -s --cacert /etc/kubernetes/pki/ca.crt \
  -H "Authorization: Bearer $TOKEN" \
  $APISERVER/api/v1/namespaces/web/pods | grep -o '"name": *"web-[^"]*"'
```

**Esito atteso**: i nomi dei Pod del Deployment `web`.

**Se non corrisponde**: risposta 403. Controlla di aver generato il token per `lettore` nel namespace `web` (non per `default`) e di interrogare il percorso `namespaces/web`, non `namespaces/default`.

### Passo 8 — Lo stesso ruolo in un altro namespace

**Che cosa fai**: il Role vale solo in `web`. Per dare gli stessi permessi in più namespace senza riscriverli, definisci un ClusterRole e lo colleghi con un RoleBinding in ciascun namespace.

**Comandi**:

```bash
kubectl create clusterrole leggi-pod-ovunque --verb=get,list,watch --resource=pods
kubectl create namespace magazzino
kubectl create rolebinding lettore-pod -n magazzino \
  --clusterrole=leggi-pod-ovunque --serviceaccount=web:lettore

kubectl auth can-i list pods -n magazzino --as=system:serviceaccount:web:lettore
kubectl auth can-i list pods -n default   --as=system:serviceaccount:web:lettore
```

**Esito atteso**: `yes` per `magazzino`, `no` per `default`.

**Perché conta**: il ClusterRole definisce *che cosa*, il RoleBinding decide *dove*. Un ClusterRoleBinding darebbe gli stessi permessi in tutti i namespace: è la scelta da evitare quando non serve. È la prima domanda della verifica del modulo.

**Verifica finale**: al passo 2 il Deployment ha avuto tre Pod su quattro richiesti; `kubectl auth can-i` risponde `yes` per `list` e `no` per `delete`; la chiamata con curl restituisce l'elenco dei Pod; il ServiceAccount legge i Pod anche in `magazzino`, ma non in `default`.

---

## Prima del modulo 7: il namespace del pomeriggio

L'esercizio 7.1 si svolge nel namespace `corso-g2`. Crealo e rendilo il namespace predefinito del tuo contesto: così non devi scrivere `-n corso-g2` in ogni comando.

```bash
kubectl create namespace corso-g2
kubectl config set-context --current --namespace=corso-g2
kubectl config view --minify | grep namespace
```

**Esito atteso**: l'ultima riga mostra `namespace: corso-g2`.

---

# Esercizio 7.1 — Deployment e DaemonSet

**Durata**: 45 minuti. Il passo 10 è facoltativo.
**Obiettivo**: un Deployment aggiornato e riportato indietro da un errore, controllato da sonde e da un HPA, un Pod isolato dal suo gruppo, un DaemonSet su tutti e tre i nodi.

Tutti i passi si eseguono su `k8s-cp`, nella cartella `~/corso/g2`.

### Passo 1 — Generare e applicare un Deployment

**Che cosa fai**: generi il manifesto di un Deployment da tre repliche, lo leggi e lo applichi.

**Comandi**:

```bash
kubectl create deployment web --image=nginx:1.27 --replicas=3 $do > deploy-web.yaml
cat deploy-web.yaml
kubectl apply -f deploy-web.yaml
kubectl get deploy,rs,pods -l app=web
```

**Esito atteso**: un Deployment `web` con `READY 3/3`, un ReplicaSet con un nome del tipo `web-5d4f8c7b9d`, tre Pod il cui nome inizia con quello del ReplicaSet.

**Leggi il file**: trova `spec.selector.matchLabels` e `spec.template.metadata.labels`. Che cosa hanno in comune? ______________________

### Passo 2 — Un aggiornamento progressivo

**Che cosa fai**: cambi l'immagine e segui l'aggiornamento. Per vederlo bene, apri una seconda finestra su `k8s-cp` e osserva i ReplicaSet.

**Comandi** (nella seconda finestra):

```bash
kubectl get rs -l app=web -w
```

**Comandi** (nella prima finestra):

```bash
kubectl set image deployment/web nginx=nginx:1.28
kubectl rollout status deployment/web
```

**Esito atteso**: nella seconda finestra compare un nuovo ReplicaSet che sale da 0 a 3, mentre il vecchio scende da 3 a 0. `rollout status` termina con *successfully rolled out*.

**Perché conta**: il vecchio ReplicaSet non viene cancellato. Resta con zero repliche, pronto per il ritorno indietro.

### Passo 3 — Un aggiornamento che si blocca

**Che cosa fai**: aggiorni a un'immagine che non esiste e osservi che cosa succede ai Pod in esecuzione.

**Comandi**:

```bash
kubectl set image deployment/web nginx=nginx:9.99-inesistente
kubectl rollout status deployment/web --timeout=60s
kubectl get pods -l app=web
kubectl get rs -l app=web
```

**Esito atteso**: `rollout status` termina per timeout. Nell'elenco dei Pod ne vedi uno o due nuovi in `ErrImagePull` o `ImagePullBackOff`, e almeno due vecchi ancora `Running`.

**Annota**: quanti Pod vecchi sono ancora in esecuzione? ______ Quale parametro della strategia lo determina? ______________________

**Perché conta**: con la strategia RollingUpdate, un Pod vecchio viene tolto solo quando uno nuovo diventa Ready. Un errore nell'aggiornamento non interrompe il servizio.

### Passo 4 — Tornare indietro

**Comandi**:

```bash
kubectl rollout history deployment/web
kubectl rollout undo deployment/web
kubectl rollout status deployment/web
kubectl get deployment web -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl rollout history deployment/web
```

**Esito atteso**: l'immagine torna `nginx:1.28`. La cronologia ha ancora tre righe, ma i numeri sono cambiati: la revisione ripristinata prende il numero più alto.

**Se non corrisponde**: se l'immagine torna `nginx:1.27`, hai eseguito `undo` due volte. Usa `kubectl rollout undo deployment/web --to-revision=<numero>` indicando la revisione con `nginx:1.28`.

### Passo 5 — Scalare

**Comandi**:

```bash
kubectl scale deployment web --replicas=5
kubectl get pods -l app=web
kubectl scale deployment web --replicas=3
kubectl rollout history deployment/web
```

**Esito atteso**: cinque Pod, poi di nuovo tre. La cronologia non ha righe nuove.

**Perché conta**: il numero di repliche non fa parte del modello dei Pod. Cambiarlo non crea una revisione.

### Passo 6 — Le sonde

**Che cosa fai**: aggiungi al Deployment una sonda di prontezza e una di vitalità, poi rendi un Pod non pronto e osservi la differenza fra le due.

Crea il file `sonde.yaml`. Contiene solo la parte del Deployment da aggiungere:

```yaml
spec:
  template:
    spec:
      containers:
      - name: nginx
        readinessProbe:
          httpGet:
            path: /
            port: 80
          periodSeconds: 5
        livenessProbe:
          tcpSocket:
            port: 80
          initialDelaySeconds: 5
          periodSeconds: 10
```

**Comandi**:

```bash
kubectl patch deployment web --patch-file sonde.yaml
kubectl rollout status deployment/web
POD=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl exec $POD -- rm /usr/share/nginx/html/index.html
kubectl get pods -l app=web -w
```

Dopo circa quindici secondi interrompi `-w` con Ctrl+C.

```bash
kubectl describe pod $POD | grep -i -A2 readiness
kubectl get deployment web
```

**Esito atteso**: il Pod `$POD` mostra `READY 0/1` ma resta `Running`, con `RESTARTS 0`. Fra gli eventi compare *Readiness probe failed: HTTP probe failed with statuscode: 403*. Il Deployment mostra `READY 2/3`.

**Annota**: perché il container non viene riavviato? ______________________

**Ripristino**:

```bash
kubectl delete pod $POD
kubectl get deployment web
```

**Esito atteso**: il ReplicaSet crea un Pod nuovo, con la pagina originale. Il Deployment torna a `READY 3/3`.

**Perché conta**: la readiness toglie un Pod dal traffico senza toccarlo; la liveness lo riavvia. Qui la liveness controlla solo la porta 80, che risponde ancora.

### Passo 7 — metrics-server e un HPA

**Che cosa fai**: installi metrics-server, dichiari le richieste di CPU del container e crei un HorizontalPodAutoscaler. Poi generi carico e osservi le repliche che aumentano.

**Comandi** (installazione di metrics-server):

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl -n kube-system patch deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl -n kube-system rollout status deployment metrics-server
kubectl top nodes
```

**Esito atteso**: dopo circa un minuto, `kubectl top nodes` mostra CPU e memoria dei tre nodi. Se risponde *Metrics API not available*, attendi trenta secondi e ripeti.

**Comandi** (richieste di CPU e HPA):

```bash
kubectl set resources deployment/web --requests=cpu=50m
kubectl rollout status deployment/web
kubectl autoscale deployment web --min=3 --max=6 --cpu=50%
kubectl get hpa web
```

**Esito atteso**: dopo un minuto, la colonna `TARGETS` mostra un valore del tipo `cpu: 0%/50%`. Se mostra `<unknown>`, le richieste di CPU mancano o metrics-server non è ancora pronto.

**Comandi** (carico): in una seconda finestra lascia aperto `kubectl get hpa web -w`. Nella prima esegui:

```bash
kubectl exec deploy/web -- timeout 120 sh -c 'while :; do :; done'
```

**Esito atteso**: entro un paio di minuti `TARGETS` supera il 50 per cento e `REPLICAS` sale fino a 6. Al termine del carico l'HPA riporta le repliche a 3 dopo circa cinque minuti: non attendere, prosegui con il passo 8.

**Annota**: che cosa succede se ora esegui `kubectl scale deployment web --replicas=1`? ______________________

**Perché conta**: con un HPA attivo, il numero di repliche lo decide l'HPA. Un `kubectl scale` manuale viene annullato al controllo successivo.

### Passo 8 — Isolare un Pod cambiando la label

**Che cosa fai**: togli un Pod dal gruppo cambiandogli la label `app`, e osservi la reazione del ReplicaSet.

**Comandi**:

```bash
POD=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
echo $POD
kubectl label pod $POD app=debug --overwrite
kubectl get pods --show-labels
```

**Esito atteso**: i Pod con `app=web` tornano al numero di prima, perché il ReplicaSet ne ha creato uno nuovo. Il Pod isolato è ancora `Running`, con `app=debug`.

**Verifica il proprietario**:

```bash
kubectl get pod $POD -o jsonpath='{.metadata.ownerReferences}{"\n"}'
```

**Esito atteso**: nessun output. Il Pod non appartiene più ad alcun ReplicaSet: se non lo cancelli tu, resta in esecuzione.

### Passo 9 — Un DaemonSet

**Che cosa fai**: non esiste `kubectl create daemonset`. Generi un Deployment e lo trasformi in DaemonSet.

**Comandi**:

```bash
kubectl create deployment agente --image=busybox:1.36 $do -- sleep infinity > ds-agente.yaml
vim ds-agente.yaml
```

Nel file:

- sostituisci `kind: Deployment` con `kind: DaemonSet`;
- cancella le righe `replicas`, `strategy: {}` e `status: {}`;
- lascia invariati `selector` e `template`.

```bash
kubectl apply -f ds-agente.yaml
kubectl get ds agente
kubectl get pods -l app=agente -o wide
```

**Esito atteso**: `DESIRED 2`. Due Pod, uno su `k8s-w1` e uno su `k8s-w2`. Nessuno sul control plane.

**Annota**: perché il control plane è escluso? Cerca la risposta con `kubectl describe node k8s-cp | grep Taints`. ______________________

Ora aggiungi la toleration. In `spec.template.spec`, allo stesso livello di `containers`, inserisci:

```yaml
      tolerations:
      - key: node-role.kubernetes.io/control-plane
        effect: NoSchedule
```

```bash
kubectl apply -f ds-agente.yaml
kubectl get pods -l app=agente -o wide
```

**Esito atteso**: `DESIRED 3`, un Pod su ogni nodo.

**Se non corrisponde**: se i Pod sono zero, il selector e le label del template non corrispondono: confronta con l'appendice B.1. Se l'API rifiuta il file con *unknown field "replicas"*, hai lasciato una riga del Deployment.

**Verifica finale**: un HPA `web` con `TARGETS` valorizzato e da 3 a 6 Pod `web` con `nginx:1.28`, un Pod isolato con `app=debug`, tre Pod `agente`, uno per nodo.

### Passo 10 — Facoltativo: Recreate, pause e resume

**Che cosa fai**: se hai terminato in anticipo, confronti le due strategie di aggiornamento sullo stesso Deployment, poi fermi un aggiornamento a metà.

**Comandi** (in una seconda finestra lascia aperto `kubectl get pods -l app=web -w`):

```bash
kubectl patch deployment web -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
kubectl set image deployment/web nginx=nginx:1.27
```

Osserva la seconda finestra: tutti i Pod vecchi terminano, poi partono i nuovi.

```bash
kubectl patch deployment web -p '{"spec":{"strategy":{"type":"RollingUpdate"}}}'
kubectl rollout pause deployment/web
kubectl set image deployment/web nginx=nginx:1.28
kubectl set resources deployment/web --requests=cpu=100m
kubectl get rs -l app=web
kubectl rollout resume deployment/web
kubectl rollout status deployment/web
```

**Esito atteso**: con `Recreate` c'è un momento senza Pod `Running`. Con il Deployment in pausa, le due modifiche non creano un nuovo ReplicaSet; dopo `resume` partono insieme, in un solo aggiornamento progressivo.

**Perché conta**: `pause` serve a raccogliere più modifiche in un solo aggiornamento. Un Deployment dimenticato in pausa non applica più nulla: `kubectl rollout status` lo segnala.

---

---

# Appendice A — Recupero

### A.1 Un nodo NotReady dopo il riavvio

Esegui su quel nodo, in quest'ordine:

```bash
systemctl is-active containerd kubelet
sudo swapoff -a
lsmod | grep -E 'overlay|br_netfilter'
sysctl net.ipv4.ip_forward
sudo journalctl -u kubelet --since "10 min ago" | tail -20
```

Se i moduli mancano o `ip_forward` vale `0`, le impostazioni del Giorno 1 non erano state rese permanenti. Ripeti il passo 3 dell'esercizio 2.2 del workbook del Giorno 1, poi `sudo systemctl restart containerd kubelet`.

### A.2 Ripartire da zero con gli esercizi del pomeriggio

Se un esercizio ha lasciato il namespace in uno stato confuso, cancellalo e ricrealo:

```bash
kubectl delete namespace corso-g2
kubectl create namespace corso-g2
```

Per gli esercizi della mattina il namespace è `web`: si cancella e si ricrea allo stesso modo, ripartendo dal passo 1 dell'esercizio 6.1.

### A.3 Tornare al namespace predefinito

A fine giornata, oppure per lavorare in un altro namespace:

```bash
kubectl config set-context --current --namespace=default
```

---

# Appendice B — File completi per il confronto

### B.1 `pod-web.yaml` (esercizio 5.1, passo 2)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web
  labels:
    app: web
  annotations:
    corso/nota: "primo Pod del modulo 5"
spec:
  containers:
  - name: web
    image: nginx:1.27
```

### B.2 `limitrange.yaml` (esercizio 6.1, passo 3)

```yaml
apiVersion: v1
kind: LimitRange
metadata:
  name: limiti-web
  namespace: web
spec:
  limits:
  - type: Container
    default:
      cpu: 200m
      memory: 128Mi
    defaultRequest:
      cpu: 100m
      memory: 64Mi
```

### B.3 `cronjob-backup.yaml` (esercizio 6.1, passo 4)

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: backup
  namespace: web
spec:
  schedule: "30 2 * * *"
  jobTemplate:
    metadata:
      name: backup
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          containers:
          - name: backup
            image: busybox:1.36
            command:
            - sh
            - -c
            - date
```

### B.4 `role.yaml` e `rolebinding.yaml` (esercizio 6.1, passo 5)

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: leggi-pod
  namespace: web
rules:
- apiGroups:
  - ""
  resources:
  - pods
  verbs:
  - get
  - list
  - watch
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: lettore-pod
  namespace: web
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: leggi-pod
subjects:
- kind: ServiceAccount
  name: lettore
  namespace: web
```

### B.5 `clusterrole.yaml` e `rolebinding-magazzino.yaml` (esercizio 6.1, passo 8)

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: leggi-pod-ovunque
rules:
- apiGroups:
  - ""
  resources:
  - pods
  verbs:
  - get
  - list
  - watch
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: lettore-pod
  namespace: magazzino
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: leggi-pod-ovunque
subjects:
- kind: ServiceAccount
  name: lettore
  namespace: web
```

### B.6 `ds-agente.yaml` (esercizio 7.1, passo 9)

```yaml
apiVersion: apps/v1
kind: DaemonSet
metadata:
  labels:
    app: agente
  name: agente
spec:
  selector:
    matchLabels:
      app: agente
  template:
    metadata:
      labels:
        app: agente
    spec:
      tolerations:
      - key: node-role.kubernetes.io/control-plane
        effect: NoSchedule
      containers:
      - image: busybox:1.36
        name: busybox
        command: ["sleep", "infinity"]
        resources: {}
```

---

# Appendice C — Comandi e messaggi ricorrenti

### C.1 Comandi della giornata

| Che cosa vuoi fare | Comando |
|---|---|
| Vedere i container del nodo | `sudo crictl ps -a` |
| Leggere i log del kubelet | `sudo journalctl -u kubelet --since "10 min ago"` |
| Leggere le rotte dei Pod | `ip route` |
| Generare un manifesto | `kubectl create ... $do > file.yaml` |
| Cercare un campo | `kubectl explain <risorsa>.<campo>` |
| Leggere lo schema grezzo | `kubectl get --raw /openapi/v3/apis/<gruppo>/<versione>` |
| Vedere le richieste HTTP | `kubectl ... -v=6` |
| Verificare un permesso | `kubectl auth can-i <verbo> <risorsa> --as=<identità>` |
| Seguire un aggiornamento | `kubectl rollout status deployment/<nome>` |
| Tornare alla versione precedente | `kubectl rollout undo deployment/<nome>` |
| Vedere la cronologia | `kubectl rollout history deployment/<nome>` |
| Consumo reale | `kubectl top nodes`, `kubectl top pods` |

### C.2 Messaggi frequenti

| Messaggio | Che cosa significa | Che cosa controllare |
|---|---|---|
| `Unauthorized` (401) | Credenziali non riconosciute | Token o certificato |
| `Forbidden` (403) | Permesso mancante | Role e binding, namespace |
| `no matches for kind ... in version` | Gruppo dell'API sbagliato | `apiVersion`, con `kubectl api-resources` |
| `exceeded quota` | Quota del namespace superata | `kubectl describe quota -n <namespace>` |
| `ImagePullBackOff` | L'immagine non si scarica | Nome e tag dell'immagine, accesso al registro |
| `rollout status` che non termina | Un Pod nuovo non diventa Ready, o il Deployment è in pausa | `kubectl get pods`, `kubectl rollout resume` |
| `Metrics API not available` | metrics-server non pronto | Log di metrics-server, `--kubelet-insecure-tls` |
