# Workbook Giorno 4 — Rete, scheduling e diagnosi

Kubernetes for Administrators (CKA) · Corso in 5 giorni · Esercizi 11.1, 12.1, 13.1, 14.1 · Ripasso in stile esame

---

## Come usare questo workbook

Gli esercizi hanno la stessa struttura dei giorni precedenti. Ogni passo indica su quale macchina lavorare, che cosa fai, i comandi, l'esito atteso e, dove serve, che cosa controllare se l'esito non corrisponde. I file completi sono nell'appendice B. I comandi che introducono i guasti dell'esercizio 13.1 sono nell'appendice C. La giornata si chiude con un ripasso in stile esame.

Quando ti blocchi, scrivi in chat il numero dell'esercizio e del passo, per esempio *12.1, passo 3*, e il messaggio di errore.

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

Rispondi alle cinque domande, poi controlla ciò che serve oggi, su `k8s-cp`:

```bash
kubectl get nodes
kubectl get pods -n kube-system
helm version
kubectl get storageclass
curl -fsI https://traefik.github.io/charts/index.yaml | head -1
```

**Esito atteso**: tre nodi `Ready`; Helm risponde con la versione 4; la StorageClass `local-path` esiste; l'uscita verso Internet funziona.

Se `helm` non risponde, esegui il passo 1 dell'esercizio 8.1 del workbook del Giorno 3: serve nell'esercizio 11.1.

### Il namespace del giorno

```bash
kubectl create namespace corso-g4
kubectl config set-context --current --namespace=corso-g4
mkdir -p ~/corso/g4 && cd ~/corso/g4
echo $do                      # deve stampare: --dry-run=client -o yaml
```

### Valori comunicati dal docente

| Valore | Dove si usa | Valore del corso |
|---|---|---|
| Versione del chart Traefik | Esercizio 11.1, passo 2 | ____________ |

Le CRD di Gateway API si installano nella versione `v1.7.0`, già indicata nell'esercizio 11.1: è la prima che contiene le risorse richieste dalle versioni recenti di Traefik.

---

# Esercizio 11.1 — Traefik, Ingress e HTTPRoute

**Durata**: 40 minuti, dalle 10:10: 35 prima della pausa, 5 dopo. Il passo 7 è facoltativo se il tempo stringe.
**Obiettivo**: Traefik installato con il supporto a Ingress e a Gateway API; due applicazioni raggiungibili sulla stessa porta, una con un Ingress e una con una HTTPRoute.

Tutti i passi si eseguono su `k8s-cp`, nella cartella `~/corso/g4`.

### Passo 1 — Le CRD di Gateway API

**Che cosa fai**: installi le CRD del canale standard nella versione `v1.7.0`. Le versioni recenti di Traefik cercano la risorsa `TCPRoute` in versione `v1`, che esiste solo da questa versione: con CRD più vecchie il provider Gateway di Traefik non parte e le HTTPRoute restano senza stato.

**Comandi**:

```bash
kubectl apply --server-side --force-conflicts -f \
  https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml
kubectl get crd | grep gateway.networking.k8s.io
```

**Esito atteso**: fra le altre, le CRD `gatewayclasses`, `gateways`, `httproutes`, `grpcroutes`, `referencegrants` e `tcproutes`.

**Perché conta**: `--force-conflicts` permette di aggiornare CRD già presenti, installate in una versione precedente.

### Passo 2 — Traefik con Helm

**Comandi** (sostituisci `<versione del chart>`):

```bash
helm repo add traefik https://traefik.github.io/charts
helm repo update
helm install traefik traefik/traefik --version <versione del chart> \
  -n traefik --create-namespace \
  --set providers.kubernetesGateway.enabled=true \
  --set gateway.listeners.web.namespacePolicy.from=All \
  --set ports.web.nodePort=30080
kubectl get pods,svc -n traefik
```

**Esito atteso**: un Pod `traefik` in stato `Running`; un Service `traefik` di tipo `LoadBalancer`, con `EXTERNAL-IP` in stato `<pending>` e la porta `80:30080`. L'indirizzo esterno resta in attesa perché il cluster non ha un bilanciatore: la porta 30080 risponde comunque su ogni nodo.

**Se non corrisponde**: *additional properties 'type' not allowed* indica un `--set service.type=...` aggiunto al comando: le versioni recenti del chart non lo accettano più, toglilo. Se `helm install` rifiuta un'altra opzione, i nomi dei valori possono essere cambiati nella versione del chart. Controlla con `helm show values traefik/traefik --version <versione del chart> | grep -A5 kubernetesGateway` e chiedi al docente.

### Passo 3 — Verificare le classi e il Gateway

**Comandi**:

```bash
kubectl get ingressclass
kubectl get gatewayclass
kubectl get gateway -A
```

**Esito atteso**: un IngressClass `traefik`; una GatewayClass `traefik` con `ACCEPTED True`; un Gateway nel namespace `traefik`, con `PROGRAMMED True`.

**Se non corrisponde**: se la GatewayClass non è accettata o il Gateway manca, leggi i log con `kubectl logs -n traefik deploy/traefik | grep -i error`. Il messaggio *install the Gateway API CRDs v1.7.0 or later* indica CRD troppo vecchie: ripeti il passo 1, poi `kubectl rollout restart deploy/traefik -n traefik`.

**Annota** il nome del Gateway: ______________________ (di solito `traefik-gateway`). Lo userai al passo 6.

### Passo 4 — Le applicazioni blu e verde

**Comandi**:

```bash
kubectl create deployment blu --image=nginxdemos/hello:plain-text
kubectl create deployment verde --image=nginxdemos/hello:plain-text
kubectl expose deployment blu --port=80
kubectl expose deployment verde --port=80
kubectl get svc blu verde
```

**Esito atteso**: due Service `ClusterIP`. Per i backend di un controller non serve un NodePort.

### Passo 5 — blu con un Ingress

**Comandi**:

```bash
kubectl create ingress blu --class=traefik \
  --rule="blu.corso.local/*=blu:80" $do > ingress-blu.yaml
cat ingress-blu.yaml
kubectl apply -f ingress-blu.yaml
kubectl get ingress blu

curl -s -H "Host: blu.corso.local" http://172.16.90.11:30080 | grep 'Server name'
curl -s -o /dev/null -w '%{http_code}\n' -H "Host: sconosciuto.corso.local" http://172.16.90.11:30080
```

**Esito atteso**: la prima chiamata restituisce il nome del Pod `blu`. La seconda restituisce `404`: nessuna regola per quel nome.

**Perché conta**: l'intestazione `Host` sostituisce il DNS. In produzione il nome `blu.corso.local` punterebbe all'indirizzo del controller o del bilanciatore davanti a esso.

### Passo 6 — verde con una HTTPRoute

**Che cosa fai**: scrivi la HTTPRoute a mano. Non esiste un comando che la generi.

Crea `httproute-verde.yaml`:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: verde
spec:
  parentRefs:
  - name: traefik-gateway        # il nome annotato al passo 3
    namespace: traefik
  hostnames: ["verde.corso.local"]
  rules:
  - backendRefs:
    - name: verde
      port: 80
```

**Comandi**:

```bash
kubectl apply -f httproute-verde.yaml
kubectl describe httproute verde | grep -A12 'Status:'
curl -s -H "Host: verde.corso.local" http://172.16.90.11:30080 | grep 'Server name'
```

**Esito atteso**: nella sezione Status le condizioni `Accepted` e `ResolvedRefs` sono `True`. La chiamata restituisce il nome del Pod `verde`.

**Se non corrisponde**: se `Accepted` è `False`, leggi il campo `Message`. Le cause più frequenti sono il nome o il namespace del Gateway in `parentRefs`, oppure il Gateway che non accetta route da altri namespace: in quel caso manca l'opzione `namespacePolicy.from=All` del passo 2.

### Passo 7 — Dividere il traffico con i pesi (facoltativo)

**Che cosa fai**: crei una seconda versione di verde e le mandi il 20% del traffico.

```bash
kubectl create deployment verde-v2 --image=nginxdemos/hello:plain-text
kubectl expose deployment verde-v2 --port=80
```

In `httproute-verde.yaml` sostituisci il blocco `backendRefs` con:

```yaml
    backendRefs:
    - name: verde
      port: 80
      weight: 80
    - name: verde-v2
      port: 80
      weight: 20
```

```bash
kubectl apply -f httproute-verde.yaml
for i in $(seq 1 10); do
  curl -s -H "Host: verde.corso.local" http://172.16.90.11:30080 | grep 'Server name'
done
```

**Esito atteso**: circa otto risposte da Pod `verde-...` e circa due da Pod `verde-v2-...`. Su dieci richieste la proporzione può variare.

**Verifica finale**: `blu.corso.local` e `verde.corso.local` rispondono sulla stessa porta 30080 con applicazioni diverse. Lo Status della HTTPRoute è `Accepted`.

Lascia Traefik installato: serve nel Giorno 5, nell'esercizio 15.1 e nella simulazione d'esame.

---

# Esercizio 12.1 — Collocare i Pod

**Durata**: 40 minuti, dalle 11:45.
**Obiettivo**: leggere i motivi di un Pod Pending, guidare i Pod con label, taint e toleration, svuotare un nodo e riaprirlo.

Tutti i passi si eseguono su `k8s-cp`.

### Passo 1 — Un Pod che non entra in nessun nodo

**Che cosa fai**: crei un Pod che chiede 16 CPU e leggi perché resta Pending.

Crea `grande.yaml`:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: grande
spec:
  containers:
  - name: web
    image: nginx:1.28
    resources:
      requests:
        cpu: "16"
```

**Comandi**:

```bash
kubectl apply -f grande.yaml
kubectl get pod grande -o wide
kubectl describe pod grande | tail -5
kubectl describe node k8s-w1 | grep -A6 'Allocated resources'
```

**Esito atteso**: il Pod è `Pending`, la colonna `NODE` è vuota. L'evento `FailedScheduling` dice qualcosa come *0/3 nodes are available: 1 node(s) had untolerated taint ..., 2 Insufficient cpu*.

**Annota**: perché il control plane è indicato con un motivo diverso dai worker? ______________________

```bash
kubectl delete pod grande
```

### Passo 2 — Una label e un nodeSelector

**Comandi**:

```bash
kubectl label node k8s-w1 disco=ssd
kubectl get nodes -L disco
kubectl run su-ssd --image=nginx:1.28 $do > su-ssd.yaml
```

Nel file, sotto `spec:`, allo stesso livello di `containers:`, aggiungi:

```yaml
  nodeSelector:
    disco: ssd
```

```bash
kubectl apply -f su-ssd.yaml
kubectl get pod su-ssd -o wide
```

**Esito atteso**: il Pod gira su `k8s-w1`.

**Prova**: copia il file in `su-nvme.yaml`, cambia il nome del Pod in `su-nvme` e il valore in `disco: nvme`, applica. Il Pod resta `Pending`. Leggi il motivo con `kubectl describe pod su-nvme | tail -3`, poi cancellalo.

### Passo 3 — Un taint e una toleration

**Che cosa fai**: metti un taint a `k8s-w2`, osservi dove finiscono i Pod di un Deployment, poi crei un Pod che lo tollera. Alla fine togli il taint.

**Comandi**:

```bash
kubectl taint nodes k8s-w2 dedicato=batch:NoSchedule
kubectl create deployment carico --image=nginx:1.28 --replicas=4
kubectl get pods -l app=carico -o wide
```

**Esito atteso**: tutti e quattro i Pod su `k8s-w1`.

Crea `batch.yaml` con un Pod che tollera il taint e chiede proprio `k8s-w2`:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: batch
spec:
  nodeSelector:
    kubernetes.io/hostname: k8s-w2
  tolerations:
  - key: dedicato
    operator: Equal
    value: batch
    effect: NoSchedule
  containers:
  - name: lavoro
    image: busybox:1.36
    command: ["sleep", "infinity"]
```

```bash
kubectl apply -f batch.yaml
kubectl get pod batch -o wide
```

**Esito atteso**: il Pod `batch` gira su `k8s-w2`.

**Annota**: se togli il `nodeSelector` dal file, il Pod va per forza su `k8s-w2`? ______________________

Togli il taint, perché i passi successivi hanno bisogno di entrambi i worker:

```bash
kubectl taint nodes k8s-w2 dedicato=batch:NoSchedule-
kubectl describe node k8s-w2 | grep Taints
```

**Esito atteso**: `Taints: <none>`.

### Passo 4 — Le classi QoS

Crea `garantito.yaml`, un Pod con requests uguali ai limits:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: garantito
spec:
  containers:
  - name: web
    image: nginx:1.28
    resources:
      requests: { cpu: 100m, memory: 64Mi }
      limits:   { cpu: 100m, memory: 64Mi }
```

```bash
kubectl apply -f garantito.yaml
kubectl get pods -o custom-columns=NOME:.metadata.name,QOS:.status.qosClass
```

**Esito atteso**: `garantito` è `Guaranteed`; `su-ssd`, `batch` e i Pod `carico` sono `BestEffort`.

### Passo 5 — Svuotare k8s-w1

**Che cosa fai**: svuoti `k8s-w1` come prima di una manutenzione. Il primo tentativo si ferma: leggi il motivo.

**Comandi**:

```bash
kubectl drain k8s-w1 --ignore-daemonsets
```

**Esito atteso**: il comando si ferma con un errore che elenca i Pod che non può sfrattare: Pod senza controller, come `su-ssd`, `garantito`, e i Pod creati a mano nel Giorno 2 che girano su `k8s-w1`. Alcuni possono essere segnalati anche per volumi `emptyDir`.

**Annota**: che cosa succederà a quei Pod se aggiungi `--force`? ______________________

Accetta di cancellarli:

```bash
kubectl drain k8s-w1 --ignore-daemonsets --delete-emptydir-data --force
kubectl get nodes
kubectl get pods -A -o wide | grep -v kube-system
```

**Esito atteso**: `k8s-w1` è `Ready,SchedulingDisabled`. I Pod `carico` e il Pod di Traefik sono stati ricreati su `k8s-w2`. I Pod senza controller sono spariti.

### Passo 6 — Riaprire k8s-w1

**Comandi**:

```bash
kubectl uncordon k8s-w1
kubectl label node k8s-w1 disco-
kubectl get nodes
kubectl get pods -l app=carico -o wide
```

**Esito atteso**: tre nodi `Ready`, senza `SchedulingDisabled`. I Pod `carico` restano su `k8s-w2`: lo scheduler non sposta i Pod già collocati.

**Pulizia**:

```bash
kubectl delete deployment carico
kubectl delete pod batch --now
```

### Passo 7 — Distribuire le repliche

**Che cosa fai**: chiedi allo scheduler di distribuire sei repliche in parti uguali sui due worker.

**Comandi**:

```bash
kubectl create deployment spread --image=nginx:1.28 --replicas=6 $do > spread.yaml
vim spread.yaml
```

In `spec.template.spec`, allo stesso livello di `containers`, aggiungi:

```yaml
      topologySpreadConstraints:
      - maxSkew: 1
        topologyKey: kubernetes.io/hostname
        whenUnsatisfiable: DoNotSchedule
        labelSelector:
          matchLabels:
            app: spread
```

```bash
kubectl apply -f spread.yaml
kubectl get pods -l app=spread -o wide | awk '{print $7}' | sort | uniq -c
```

**Esito atteso**: tre Pod su `k8s-w1` e tre su `k8s-w2`. Nessuno sul control plane, che ha un taint non tollerato.

**Prova**: `kubectl scale deployment spread --replicas=7`. Il settimo Pod va su uno dei due worker: lo scarto diventa uno, ancora ammesso.

**Pulizia**: `kubectl delete deployment spread`

**Verifica finale**: i Pod sono finiti dove li hai mandati. I due worker sono schedulabili e senza taint. Le repliche di `spread` sono distribuite in parti uguali.

---

# Esercizio 13.1 — Cinque guasti da riparare

**Durata**: 65 minuti, dalle 14:10 alle 15:15. La raccolta degli esiti si fa subito dopo.
**Obiettivo**: diagnosticare e riparare cinque guasti introdotti con comandi che non ne rivelano la causa.

### Passo 1 — metrics-server e kubectl top

**Che cosa fai**: metrics-server è installato dall'esercizio 7.1. Verifichi che sia ancora attivo.

**Comandi**:

```bash
kubectl -n kube-system get deployment metrics-server
kubectl get apiservices | grep metrics
```

**Se il Deployment non esiste** (per esempio perché hai ricostruito il cluster), installalo come nell'esercizio 7.1:

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl -n kube-system patch deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl -n kube-system rollout status deployment metrics-server
```

Attendi un minuto, poi:

```bash
kubectl top nodes
kubectl top pods -A --sort-by=memory | head
```

**Esito atteso**: l'APIService `v1beta1.metrics.k8s.io` è `True`; `kubectl top nodes` mostra CPU e memoria dei tre nodi.

**Se non corrisponde**: se `kubectl top` risponde *Metrics API not available*, controlla i log con `kubectl -n kube-system logs deploy/metrics-server`. Errori di certificato indicano che il patch non è stato applicato.

### Come affrontare i guasti

Per ogni guasto:

1. Esegui il comando dell'appendice C sulla macchina indicata. Non decodificarlo: lo scopo è trovare la causa con il metodo.
2. Osserva il sintomo e applica il flusso: oggetto, eventi, log, nodo.
3. Ripara il guasto.
4. Scrivi in chat una riga: *guasto N, livello, causa*.

Usa la tabella per annotare il percorso:

| Guasto | Primo comando utile | Livello | Causa | Correzione |
|---|---|---|---|---|
| 1 | | | | |
| 2 | | | | |
| 3 | | | | |
| 4 | | | | |
| 5 | | | | |

### Passo 2 — Guasto 1: un'applicazione non parte

**Dove lo introduci**: `k8s-cp`, comando C.1.

**Sintomo**: il Deployment `negozio` non ha Pod pronti.

**Punti di partenza**: `kubectl get pods`, poi `kubectl describe` sul Pod.

### Passo 3 — Guasto 2: un Service non risponde

**Dove lo introduci**: `k8s-cp`, comando C.2.

**Sintomo**: i Pod `catalogo` sono `Running`, ma un Pod di prova non riceve risposta:

```bash
kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- wget -qO- -T 3 catalogo
```

**Punti di partenza**: i cinque controlli del modulo 10.

### Passo 4 — Guasto 3: un Deployment senza Pod in esecuzione

**Dove lo introduci**: `k8s-cp`, comando C.3.

**Sintomo**: il Deployment `report` ha `READY 0/1`.

**Punti di partenza**: lo stato del Pod e la tabella dei Pod Pending del modulo 12.

**Indicazione**: la correzione più semplice è cambiare le risorse del Deployment, con `kubectl set resources` oppure `kubectl edit`.

### Passo 5 — Guasto 4: un nodo che non accetta Pod

**Dove lo introduci**: `k8s-w2`, comando C.4, con `sudo`.

**Sintomo**: dopo circa un minuto, `kubectl get nodes` mostra un nodo diverso dagli altri.

**Punti di partenza**: le cinque domande, sul nodo interessato.

**Indicazione**: verifica che la correzione sopravviva a un riavvio della macchina.

### Passo 6 — Guasto 5: nessun Pod nuovo viene collocato

**Dove lo introduci**: `k8s-cp`, comando C.5, con `sudo`.

**Sintomo**: crea un Pod qualsiasi e osservalo.

```bash
kubectl run sentinella --image=nginx:1.28
kubectl get pod sentinella -o wide
kubectl describe pod sentinella | tail -5
```

**Punti di partenza**: l'ultima riga della tabella dei Pod Pending del modulo 12, e la sequenza di avvio del modulo 13.

**Indicazione**: la causa è in un file. Il kubelet lo rilegge da solo dopo la correzione.

**Verifica finale**:

```bash
kubectl get nodes
kubectl get pods -n corso-g4
kubectl get pods -n kube-system | grep -E 'scheduler|metrics'
```

Tre nodi `Ready`; `negozio`, `catalogo`, `report` e `sentinella` in esecuzione; scheduler e metrics-server `Running`. Hai scritto cinque cause in chat.

**Pulizia**:

```bash
kubectl delete deployment negozio catalogo report
kubectl delete service catalogo
kubectl delete pod sentinella su-ssd garantito --ignore-not-found
```

---

# Esercizio 14.1 — Una CRD e un'API aggregata

**Durata**: 20 minuti, dalle 16:00.
**Obiettivo**: installare una CRD, creare e interrogare oggetti del nuovo tipo, leggere il rifiuto di un valore non valido; poi interrogare un'API aggregata.

### Passo 1 — Applicare la CRD

Crea `crd-backup.yaml` copiando il file completo dell'appendice B.1, poi:

```bash
kubectl apply -f crd-backup.yaml
kubectl get crd backups.corso.example.com
```

**Esito atteso**: la CRD esiste, con la data di creazione.

### Passo 2 — Trovare il tipo nuovo

**Comandi**:

```bash
kubectl api-resources --api-group=corso.example.com
kubectl explain backup.spec
kubectl explain backup.spec.retention
```

**Esito atteso**: il tipo `backups`, abbreviazione `bk`, con scope `Namespaced`. `explain` mostra i tre campi dello spec e indica quali sono obbligatori.

### Passo 3 — Due oggetti Backup

Crea `backup-db.yaml`:

```yaml
apiVersion: corso.example.com/v1
kind: Backup
metadata:
  name: database-notturno
spec:
  target: database
  schedule: "0 2 * * *"
  retention: 7
```

Crea `backup-file.yaml` uguale, con nome `file-settimanale`, `target: file`, `schedule: "0 3 * * 0"`, `retention: 4`.

```bash
kubectl apply -f backup-db.yaml -f backup-file.yaml
kubectl get backups
kubectl get bk
kubectl describe bk database-notturno
```

**Esito atteso**: due Backup, con le colonne `TARGET`, `SCHEDULE` e `RETENTION` definite nella CRD.

### Passo 4 — Un valore non valido

**Che cosa fai**: provi a creare un Backup con una conservazione di 90 giorni, oltre il massimo dello schema.

```bash
sed 's/database-notturno/troppo-lungo/; s/retention: 7/retention: 90/' backup-db.yaml > backup-errato.yaml
kubectl apply -f backup-errato.yaml
```

**Esito atteso**: l'API server rifiuta l'oggetto con un messaggio che indica il campo `spec.retention` e il vincolo *should be less than or equal to 30*.

**Prova**: togli il campo `target` dal file e riapplica. Leggi il messaggio.

### Passo 5 — Cancellare la CRD

```bash
kubectl delete crd backups.corso.example.com
kubectl get bk
```

**Esito atteso**: `kubectl get bk` risponde che il tipo non esiste. I due Backup sono stati cancellati insieme alla CRD.

### Passo 6 — L'APIService di metrics-server

**Che cosa fai**: trovi l'API aggregata installata nell'esercizio 13.1 e leggi a quale Service inoltra le richieste.

```bash
kubectl get apiservices | grep -v Local
kubectl get apiservice v1beta1.metrics.k8s.io -o yaml | grep -A3 -E '^  service:|conditions:'
```

**Esito atteso**: una sola riga senza `Local`, quella di `metrics.k8s.io`, con il Service `kube-system/metrics-server` e `AVAILABLE True`.

**Annota**: in quale colonna si vede che le CRD, come quella di Gateway API, sono servite dall'API server stesso? ______________________

### Passo 7 — Chiamare l'API delle metriche

```bash
kubectl get --raw /apis/metrics.k8s.io/v1beta1/nodes | jq '.items[] | {nodo: .metadata.name, uso: .usage}'
kubectl top nodes
```

**Esito atteso**: per ogni nodo, `cpu` e `memory`. Sono gli stessi valori di `kubectl top nodes`, in unità diverse.

**Perché conta**: `kubectl top` non ha un canale speciale. Chiama un percorso dell'API, che l'API server inoltra a metrics-server.

**Verifica finale**: hai visto i due Backup con le colonne aggiunte e il rifiuto del valore 90; `get --raw` ha restituito le misure dei nodi.

---

# Ripasso in stile esame — Giorno 4

**Durata**: 30 minuti: 20 di lavoro, dalle 16:25, e 10 di correzione.
**Obiettivo**: cinque compiti sugli argomenti di oggi, compreso un guasto da riparare. È la prova generale della simulazione di domani.

Tutti i compiti si svolgono su `k8s-cp`, nel namespace `ripasso-g4`: indica `-n ripasso-g4` in ogni comando. I file di risposta vanno in `~/ripasso`.

```bash
kubectl create namespace ripasso-g4
mkdir -p ~/ripasso
kubectl run rotto --image=nginx:0.0.0 -n ripasso-g4
```

L'ultimo comando prepara il compito 3: eseguilo adesso, senza correggerlo.

### Compito 1 — Un'applicazione dietro Gateway API

Crea il Deployment `eco` con l'immagine `nginxdemos/hello:plain-text` e un Service `eco` sulla porta 80. Crea la HTTPRoute `eco`, collegata al Gateway di Traefik dell'esercizio 11.1, che inoltra al Service `eco` le richieste per l'host `eco.corso.local`.

**Controllo**: `curl -s -H "Host: eco.corso.local" http://172.16.90.11:30080 | grep 'Server name'` restituisce il nome di un Pod `eco-...`.

### Compito 2 — Un nodo che respinge

Metti sul nodo `k8s-w2` il taint `ripasso=si:NoSchedule`. Crea il Pod `ospite`, con l'immagine `nginx:1.28`, che deve essere collocato su `k8s-w2` e su nessun altro nodo. Quando il Pod è in esecuzione, togli il taint.

**Controllo**: `kubectl get pod ospite -n ripasso-g4 -o wide` mostra `k8s-w2`; `kubectl describe node k8s-w2 | grep Taints` mostra `<none>`.

### Compito 3 — Un Pod che non parte

Il Pod `rotto` non è in esecuzione. Trova la causa e correggila senza cancellare e ricreare il Pod. L'immagine corretta è `nginx:1.28`.

**Controllo**: `kubectl get pod rotto -n ripasso-g4` mostra `Running` e il numero di riavvii è `0` oppure basso; l'età del Pod non si è azzerata.

### Compito 4 — Chi consuma di più

Scrivi nel file `~/ripasso/top.txt` il nodo che usa più memoria e i tre Pod che usano più CPU in tutto il cluster.

**Controllo**: il file contiene una riga di nodo e tre righe di Pod, in ordine decrescente.

### Compito 5 — Le CRD di Gateway API

Scrivi nel file `~/ripasso/crd.txt` il numero di CRD del gruppo `gateway.networking.k8s.io` installate nel cluster e, sotto, la descrizione del campo `spec.hostnames` della HTTPRoute.

**Controllo**: la prima riga del file è un numero; sotto compare il testo della documentazione del campo.

### Il tuo risultato

| Compito | Completato |
|---|---|
| 1. Un'applicazione dietro Gateway API | ☐ |
| 2. Un nodo che respinge | ☐ |
| 3. Un Pod che non parte | ☐ |
| 4. Chi consuma di più | ☐ |
| 5. Le CRD di Gateway API | ☐ |

A fine correzione cancella il namespace del ripasso e controlla che `k8s-w2` non abbia taint:

```bash
kubectl delete namespace ripasso-g4
kubectl describe node k8s-w2 | grep Taints
```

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

### A.2 Lo scheduler o un altro componente del control plane non parte

```bash
sudo crictl ps -a | grep -E 'scheduler|controller|apiserver|etcd'
sudo crictl logs <id del container>
sudo ls /etc/kubernetes/manifests
```

Correggi il manifesto indicato dai log; il kubelet lo rilegge da solo. Non lasciare copie dei manifesti in quella cartella.

### A.3 Un worker con taint o non schedulabile

```bash
kubectl describe node k8s-w1 | grep -E 'Taints|Unschedulable'
kubectl taint nodes k8s-w2 dedicato=batch:NoSchedule-
kubectl uncordon k8s-w1
```

### A.4 Tornare al contesto amministrativo

```bash
kubectl config get-contexts
kubectl config use-context kubernetes-admin@kubernetes
```

### A.5 Reinstallare Traefik

```bash
helm uninstall traefik -n traefik
kubectl delete namespace traefik
```

Poi ripeti i passi 2 e 3 dell'esercizio 11.1. Le CRD di Gateway API restano installate.

---

# Appendice B — File completi

### B.1 `crd-backup.yaml` (esercizio 14.1)

```yaml
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: backups.corso.example.com
spec:
  group: corso.example.com
  scope: Namespaced
  names:
    kind: Backup
    plural: backups
    singular: backup
    shortNames: [bk]
  versions:
  - name: v1
    served: true
    storage: true
    additionalPrinterColumns:
    - name: Target
      type: string
      jsonPath: .spec.target
    - name: Schedule
      type: string
      jsonPath: .spec.schedule
    - name: Retention
      type: integer
      jsonPath: .spec.retention
    schema:
      openAPIV3Schema:
        type: object
        properties:
          spec:
            type: object
            required: [target, schedule]
            properties:
              target:
                type: string
                description: Che cosa salvare
              schedule:
                type: string
                description: Pianificazione in formato cron
              retention:
                type: integer
                minimum: 1
                maximum: 30
                description: Giorni di conservazione
```

### B.2 `ingress-blu.yaml` (esercizio 11.1, passo 5)

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: blu
spec:
  ingressClassName: traefik
  rules:
  - host: blu.corso.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: blu
            port:
              number: 80
```

---

### B.3 `spread.yaml` (esercizio 12.1, passo 7)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  labels:
    app: spread
  name: spread
spec:
  replicas: 6
  selector:
    matchLabels:
      app: spread
  template:
    metadata:
      labels:
        app: spread
    spec:
      topologySpreadConstraints:
      - maxSkew: 1
        topologyKey: kubernetes.io/hostname
        whenUnsatisfiable: DoNotSchedule
        labelSelector:
          matchLabels:
            app: spread
      containers:
      - image: nginx:1.28
        name: nginx
```

---

---

# Appendice C — Comandi dei guasti (esercizio 13.1)

Ogni comando decodifica ed esegue un breve script. Copia il blocco intero nel terminale della macchina indicata. Non decodificarlo prima: lo scopo è trovare la causa con il metodo.

### C.1 Guasto 1 — su k8s-cp

```bash
base64 -d <<'FINE' | bash
a3ViZWN0bCAtbiBjb3Jzby1nNCBjcmVhdGUgZGVwbG95bWVudCBuZWdvemlvIC0t
aW1hZ2U9bmdpbng6MS4yODggLS1yZXBsaWNhcz0yCg==
FINE
```

### C.2 Guasto 2 — su k8s-cp

```bash
base64 -d <<'FINE' | bash
a3ViZWN0bCAtbiBjb3Jzby1nNCBjcmVhdGUgZGVwbG95bWVudCBjYXRhbG9nbyAt
LWltYWdlPW5naW54ZGVtb3MvaGVsbG86cGxhaW4tdGV4dCAtLXJlcGxpY2FzPTIK
a3ViZWN0bCAtbiBjb3Jzby1nNCBleHBvc2UgZGVwbG95bWVudCBjYXRhbG9nbyAt
LXBvcnQ9ODAKa3ViZWN0bCAtbiBjb3Jzby1nNCBwYXRjaCBzZXJ2aWNlIGNhdGFs
b2dvIC1wICd7InNwZWMiOnsic2VsZWN0b3IiOnsiYXBwIjoiY2F0YWxnbyJ9fX0n
Cg==
FINE
```

### C.3 Guasto 3 — su k8s-cp

```bash
base64 -d <<'FINE' | bash
a3ViZWN0bCAtbiBjb3Jzby1nNCBjcmVhdGUgZGVwbG95bWVudCByZXBvcnQgLS1p
bWFnZT1idXN5Ym94OjEuMzYgLS1kcnktcnVuPWNsaWVudCAtbyB5YW1sIC0tIHNs
ZWVwIGluZmluaXR5IFwKIHwga3ViZWN0bCBzZXQgcmVzb3VyY2VzIC0tbG9jYWwg
LWYgLSAtLXJlcXVlc3RzPWNwdT0yMCAtbyB5YW1sIFwKIHwga3ViZWN0bCAtbiBj
b3Jzby1nNCBhcHBseSAtZiAtCg==
FINE
```

### C.4 Guasto 4 — su k8s-w2

```bash
base64 -d <<'FINE' | sudo bash
c3lzdGVtY3RsIGRpc2FibGUgLS1ub3cga3ViZWxldAo=
FINE
```

### C.5 Guasto 5 — su k8s-cp

```bash
base64 -d <<'FINE' | sudo bash
c2VkIC1pICdzIy0ta3ViZWNvbmZpZz0vZXRjL2t1YmVybmV0ZXMvc2NoZWR1bGVy
LmNvbmYjLS1rdWJlY29uZmlnPS9ldGMva3ViZXJuZXRlcy9zY2hlZHVsZXIuY29u
ZmYjJyAvZXRjL2t1YmVybmV0ZXMvbWFuaWZlc3RzL2t1YmUtc2NoZWR1bGVyLnlh
bWwK
FINE
```

---

# Appendice D — Comandi e messaggi ricorrenti

### D.1 Comandi della giornata

| Che cosa vuoi fare | Comando |
|---|---|
| Provare una regola senza DNS | `curl -H "Host: <nome>" http://172.16.90.11:30080` |
| Stato di una HTTPRoute | `kubectl describe httproute <nome>`, sezione *Status* |
| Leggere perché un Pod è Pending | `kubectl describe pod <nome> \| tail` |
| Etichettare un nodo | `kubectl label node <nodo> chiave=valore` |
| Aggiungere e togliere un taint | `kubectl taint nodes <nodo> k=v:NoSchedule` e lo stesso con `-` finale |
| Svuotare e riaprire un nodo | `kubectl drain <nodo> --ignore-daemonsets`, `kubectl uncordon <nodo>` |
| Vedere gli avvisi del cluster | `kubectl events -A --types=Warning` |
| Log del tentativo precedente | `kubectl logs <pod> --previous` |
| Container senza API server | `sudo crictl ps -a`, `sudo crictl logs <id>` |
| Consumo reale | `kubectl top nodes`, `kubectl top pods` |
| API aggregate | `kubectl get apiservices`, `kubectl get --raw <percorso>` |

### D.2 Messaggi frequenti

| Messaggio | Che cosa significa | Che cosa controllare |
|---|---|---|
| `404` dal controller | Nessuna regola per quell'host | `host` dell'Ingress o `hostnames` della HTTPRoute |
| HTTPRoute senza `Parents` nello stato | Il provider Gateway di Traefik non è partito | Log di Traefik, versione delle CRD (v1.7.0 o successiva) |
| HTTPRoute con `Accepted: False` | Il Gateway non accetta la regola | `parentRefs` e `namespacePolicy` del Gateway |
| `additional properties 'type' not allowed` | Opzione non più accettata dal chart | Togliere `--set service.type=...` |
| `Insufficient cpu` | Requests oltre lo spazio libero | Requests, `describe node` |
| `had untolerated taint` | Taint senza toleration | `describe node`, toleration del Pod |
| `cannot delete Pods ... (use --force ...)` | drain trova Pod senza controller | Decidere se cancellarli |
| `connection refused` su 6443 | API server fermo | `crictl ps -a`, manifesti statici |
