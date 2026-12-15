# Workbook Giorno 3 — Pacchetti, dati e servizi

Kubernetes for Administrators (CKA) · Corso in 5 giorni · Esercizi 8.1, 9.1, 9.2, 10.1 · Ripasso in stile esame

---

## Come usare questo workbook

Gli esercizi hanno la stessa struttura dei giorni precedenti. Ogni passo indica su quale macchina lavorare, che cosa fai, i comandi, l'esito atteso e, dove serve, che cosa controllare se l'esito non corrisponde. La versione completa dei file YAML è nell'appendice B, solo per il confronto finale. La giornata si chiude con un ripasso in stile esame: cinque compiti, senza la guida passo per passo.

Quando ti blocchi, scrivi in chat il numero dell'esercizio e del passo, per esempio *9.1, passo 3*, e il messaggio di errore.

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
kubectl config view --minify | grep server      # https://k8s-api:6443
kubectl top nodes
curl -fsI https://get.helm.sh | head -1
```

**Esito atteso**: tre nodi `Ready`; il server del kubeconfig è `k8s-api`; `kubectl top nodes` mostra tre righe; l'uscita verso Internet funziona.

Se `kubectl top` non risponde, metrics-server manca: esegui il passo 7 dell'esercizio 7.1 del workbook del Giorno 2.

### Il namespace del giorno

```bash
kubectl create namespace corso-g3
kubectl config set-context --current --namespace=corso-g3
mkdir -p ~/corso/g3 && cd ~/corso/g3
echo $do                      # deve stampare: --dry-run=client -o yaml
```

### Valori comunicati dal docente

| Valore | Dove si usa | Valore del corso |
|---|---|---|
| Versione di Helm | Esercizio 8.1, passo 1 | ____________ (per esempio `4.1.0`; Helm 3 non riceve più correzioni di sicurezza da novembre 2026) |
| Versione di local-path-provisioner | Esercizio 9.1, passo 4 | ____________ |

---

# Esercizio 8.1 — Helm e Kustomize

**Durata**: 55 minuti, dalle 9:50: 25 per Helm, 25 per Kustomize. Il passo 9 è facoltativo.
**Obiettivo**: una release Helm con tre revisioni e un overlay Kustomize di produzione.

Tutti i passi si eseguono su `k8s-cp`.

### Passo 1 — Installare Helm

**Che cosa fai**: scarichi il binario di Helm, nella versione comunicata dal docente, e lo copi in una cartella del percorso di sistema.

**Comandi** (sostituisci `<versione>` con quella comunicata dal docente):

```bash
cd ~/corso/g3
curl -fsSLO https://get.helm.sh/helm-v<versione>-linux-amd64.tar.gz
tar xzf helm-v<versione>-linux-amd64.tar.gz
sudo mv linux-amd64/helm /usr/local/bin/helm
helm version
```

**Esito atteso**: `helm version` stampa la versione scaricata.

**Se non corrisponde**: se `curl` non scarica nulla, il control plane non raggiunge `get.helm.sh`. Segnalalo subito al docente: senza Helm non puoi fare neanche l'esercizio 11.1.

### Passo 2 — Leggere i valori del chart

**Che cosa fai**: leggi i valori del chart podinfo e scrivi in un file solo quelli che vuoi cambiare.

**Comandi**:

```bash
CHART=oci://ghcr.io/stefanprodan/charts/podinfo
helm show chart $CHART
helm show values $CHART | less
```

Cerca `replicaCount` e, nella sezione `ui`, la chiave `message`. Poi crea il file `valori-podinfo.yaml`:

```yaml
replicaCount: 2
ui:
  message: "Corso OEC129"
```

### Passo 3 — Installare la release

**Comandi**:

```bash
helm install podinfo $CHART -f valori-podinfo.yaml
helm list
kubectl get deploy,svc,pods -l app.kubernetes.io/name=podinfo
```

**Esito atteso**: la release `podinfo` in stato `deployed`, revisione 1, con due Pod.

**Verifica il messaggio**:

```bash
kubectl port-forward svc/podinfo 9898:9898 &
sleep 2; curl -s localhost:9898 | grep message
kill %1
```

**Esito atteso**: la riga `"message": "Corso OEC129"`.

### Passo 4 — Aggiornare la release

**Che cosa fai**: cambi il messaggio e le repliche nel file, poi aggiorni. Ricorda di passare di nuovo il file.

Modifica `valori-podinfo.yaml`: `replicaCount: 3` e `message: "Corso OEC129 — versione 2"`.

**Comandi**:

```bash
helm upgrade podinfo $CHART -f valori-podinfo.yaml
helm history podinfo
helm get values podinfo
kubectl get pods -l app.kubernetes.io/name=podinfo
```

**Esito atteso**: revisione 2, tre Pod. `helm get values` mostra i valori del tuo file.

**Prova**: esegui `helm upgrade podinfo $CHART --set replicaCount=3` senza `-f` e controlla di nuovo `helm get values podinfo`. Che cosa è successo al messaggio? ______________________ Poi ripeti l'upgrade con il file.

### Passo 5 — Tornare alla prima revisione

**Comandi**:

```bash
helm rollback podinfo 1
helm history podinfo
kubectl get pods -l app.kubernetes.io/name=podinfo
kubectl get secrets -l owner=helm
```

**Esito atteso**: la cronologia ha una revisione in più, con descrizione *Rollback to 1*. I Pod tornano due. Ogni revisione ha un Secret del tipo `sh.helm.release.v1.podinfo.vN`.

**Perché conta**: il rollback non cancella la storia: crea una revisione nuova con i valori di quella indicata.

### Passo 6 — Una base Kustomize

**Che cosa fai**: crei una base con un Deployment e un Service, chiamati `negozio` per non confondersi con il Deployment `web` dell'esercizio 7.1. Il Deployment legge le variabili da una ConfigMap che sarà generata dall'overlay.

**Comandi**:

```bash
mkdir -p ~/corso/g3/app/base ~/corso/g3/app/overlays/prod
cd ~/corso/g3/app/base
kubectl create deployment negozio --image=nginx:1.28 $do > deployment.yaml
kubectl create service clusterip negozio --tcp=80:80 $do > service.yaml
```

In `deployment.yaml`, sotto il container `nginx`, aggiungi allo stesso livello di `image`:

```yaml
        envFrom:
        - configMapRef:
            name: negozio-config
```

Crea `kustomization.yaml` nella base:

```yaml
resources:
- deployment.yaml
- service.yaml
```

Controlla il risultato senza applicarlo:

```bash
kubectl kustomize .
```

**Esito atteso**: i due manifesti, uno dopo l'altro, separati da `---`.

### Passo 7 — L'overlay di produzione

Crea `~/corso/g3/app/overlays/prod/kustomization.yaml`:

```yaml
resources:
- ../../base
namePrefix: prod-
namespace: corso-g3
replicas:
- name: negozio
  count: 4
configMapGenerator:
- name: negozio-config
  literals:
  - AMBIENTE=produzione
  - COLORE=blu
```

**Comandi**:

```bash
cd ~/corso/g3/app/overlays/prod
kubectl kustomize .
```

**Esito atteso**: tre oggetti: una ConfigMap `prod-negozio-config-<hash>`, un Service `prod-negozio`, un Deployment `prod-negozio` con `replicas: 4` e con `envFrom` che punta alla ConfigMap con l'hash.

### Passo 8 — Applicare e confrontare

**Comandi**:

```bash
kubectl apply -k .
kubectl get cm,svc,deploy | grep prod-
kubectl get deploy prod-negozio -o jsonpath='{.spec.template.spec.containers[0].envFrom}{"\n"}'
kubectl exec deploy/prod-negozio -- env | grep -E 'AMBIENTE|COLORE'
```

**Esito atteso**: il nome della ConfigMap nel Deployment coincide con quello stampato da `kubectl kustomize`. Il container vede `AMBIENTE=produzione` e `COLORE=blu`.

**Prova**: cambia `COLORE=blu` in `COLORE=verde` e ripeti `kubectl apply -k .`. Il nome della ConfigMap cambia e il Deployment esegue un aggiornamento progressivo da solo. Verificalo con `kubectl rollout history deployment/prod-negozio`.

### Passo 9 — Facoltativo: un chart da vicino

**Che cosa fai**: se hai terminato in anticipo, generi un chart di esempio, ne leggi la struttura, cambi un valore e controlli il risultato senza installarlo.

**Comandi**:

```bash
cd ~/corso/g3
helm create negozio-chart
find negozio-chart -type f | sort
grep -n replicaCount negozio-chart/values.yaml negozio-chart/templates/deployment.yaml

helm template prova ./negozio-chart | grep -E '^kind:|replicas:'
sed -i 's/^replicaCount: 1/replicaCount: 3/' negozio-chart/values.yaml
helm lint ./negozio-chart
helm template prova ./negozio-chart | grep replicas:
```

**Esito atteso**: la struttura con `Chart.yaml`, `values.yaml` e la cartella `templates`. Il valore `replicaCount` è usato in `deployment.yaml` come `{{ .Values.replicaCount }}`. Prima della modifica `replicas: 1`, dopo `replicas: 3`. `helm lint` termina con *1 chart(s) linted, 0 chart(s) failed*.

**Annota**: quali tipi di oggetto genera il chart di esempio? ______________________

Il chart non si installa: serve a leggere.

**Verifica finale**: `helm history podinfo` mostra almeno tre revisioni, l'ultima con *Rollback to 1*. L'overlay ha creato `prod-negozio` con quattro repliche e una ConfigMap con l'hash nel nome. Se hai svolto il passo 9, il chart creato con `helm create` genera tre repliche dopo la modifica.

---

---

# Esercizio 9.1 — Volumi persistenti

**Durata**: 50 minuti, dalle 12:10 al pranzo.
**Obiettivo**: un PV e una PVC collegati a mano, un file che sopravvive al Pod, un volume creato in modo dinamico.

I comandi `kubectl` si eseguono su `k8s-cp`. Il passo 1 richiede un comando su `k8s-w1`.

### Passo 1 — Un PersistentVolume

**Su quale macchina**: `k8s-w1`, poi `k8s-cp`.

**Che cosa fai**: prepari la cartella sul worker, poi scrivi un PV di tipo hostPath. Non esiste un comando che generi un PV: lo scrivi tu.

Su `k8s-w1`:

```bash
sudo mkdir -p /srv/dati
```

Su `k8s-cp`, crea `pv-dati.yaml` con questa struttura:

- `apiVersion: v1` e `kind: PersistentVolume`, nome `pv-dati` (un PV non ha namespace);
- in `spec`: `capacity.storage: 1Gi`, `accessModes: [ReadWriteOnce]`, `storageClassName: manuale`, `persistentVolumeReclaimPolicy: Retain`;
- `hostPath.path: /srv/dati`.

```bash
kubectl apply -f pv-dati.yaml
kubectl get pv
```

**Esito atteso**: `pv-dati` con stato `Available`.

### Passo 2 — Una PersistentVolumeClaim

Crea `pvc-dati.yaml`: `kind: PersistentVolumeClaim`, nome `dati`, stessi `accessModes` e `storageClassName` del PV, `resources.requests.storage: 500Mi`.

```bash
kubectl apply -f pvc-dati.yaml
kubectl get pv,pvc
```

**Esito atteso**: entrambi `Bound`. La PVC mostra `CAPACITY 1Gi`, non 500Mi: ottiene il PV intero.

**Se non corrisponde**: se la PVC resta `Pending`, esegui `kubectl describe pvc dati`. La causa più frequente è `storageClassName` scritto diversamente nei due file.

### Passo 3 — Un file che sopravvive al Pod

**Che cosa fai**: monti la PVC in un Pod fissato su `k8s-w1`, scrivi un file, cancelli il Pod e lo ricrei.

Crea `pod-dati.yaml`:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: scrittore
spec:
  nodeName: k8s-w1
  containers:
  - name: shell
    image: busybox:1.36
    command: ["sleep", "infinity"]
    volumeMounts:
    - name: dati
      mountPath: /dati
  volumes:
  - name: dati
    persistentVolumeClaim:
      claimName: dati
```

**Comandi**:

```bash
kubectl apply -f pod-dati.yaml
kubectl exec scrittore -- sh -c 'date > /dati/prova.txt; cat /dati/prova.txt'
kubectl delete pod scrittore --now
kubectl apply -f pod-dati.yaml
kubectl exec scrittore -- cat /dati/prova.txt
```

**Esito atteso**: il secondo `cat` stampa la stessa data del primo.

**Perché conta**: `nodeName` serve perché il volume hostPath esiste solo su `k8s-w1`. Su un altro nodo il Pod troverebbe una cartella vuota: è il limite di hostPath visto nel modulo.

### Passo 4 — Installare local-path-provisioner

**Che cosa fai**: installi il provisioner dinamico più semplice: crea i volumi come cartelle sul disco del nodo in cui gira il Pod.

**Comandi** (sostituisci la versione con quella indicata in *Prima di iniziare*):

```bash
LP=<versione di local-path-provisioner>
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/$LP/deploy/local-path-storage.yaml
kubectl get pods -n local-path-storage
kubectl get storageclass
```

**Esito atteso**: un Pod `local-path-provisioner` in `Running`; la classe `local-path` con `VOLUMEBINDINGMODE WaitForFirstConsumer` e `RECLAIMPOLICY Delete`.

### Passo 5 — Una PVC dinamica

Crea `pvc-dinamica.yaml`: `kind: PersistentVolumeClaim`, nome `dinamica`, `accessModes: [ReadWriteOnce]`, `storageClassName: local-path`, `resources.requests.storage: 100Mi`. Poi un Pod che la usa, partendo da `pod-dati.yaml`: copialo in `pod-dinamico.yaml`, cambia il nome in `dinamico`, togli `nodeName` e usa `claimName: dinamica`.

```bash
kubectl apply -f pvc-dinamica.yaml
kubectl get pvc dinamica                 # Pending
kubectl apply -f pod-dinamico.yaml
kubectl get pvc dinamica                 # Bound
kubectl get pv
kubectl get pod dinamico -o wide
```

**Esito atteso**: la PVC resta `Pending` finché il Pod non esiste: è il comportamento di `WaitForFirstConsumer`, non un errore. Dopo la creazione del Pod la PVC è `Bound` e compare un PV con un nome generato, politica `Delete`.

**Annota**: su quale nodo è finito il Pod? È lo stesso nodo del volume? ______________________

### Passo 6 — Cancellare la PVC dinamica

```bash
kubectl delete pod dinamico --now
kubectl delete pvc dinamica
kubectl get pv
```

**Esito atteso**: il PV generato sparisce insieme alla PVC. `pv-dati`, con politica `Retain`, resta invece `Bound` alla PVC `dati`.

**Perché conta**: la politica `Delete`, predefinita nelle StorageClass, cancella i dati con la PVC. È il motivo per cui le PVC di produzione si cancellano con cautela.

**Verifica finale**: il file `prova.txt` sopravvive alla ricreazione del Pod. La PVC dinamica crea il proprio PV, che sparisce con lei.

---

# Esercizio 9.2 — ConfigMap e Secret

**Durata**: 15 minuti, dalle 14:00.
**Obiettivo**: un Pod configurato con ConfigMap e Secret; l'osservazione di che cosa cambia quando la configurazione cambia.

Tutti i passi si eseguono su `k8s-cp`.

### Passo 1 — Una ConfigMap da letterali e da file

**Comandi**:

```bash
cd ~/corso/g3
echo "Benvenuto nel corso OEC129" > benvenuto.txt
kubectl create configmap config-app \
  --from-literal=LIVELLO=info \
  --from-literal=LINGUA=it \
  --from-file=benvenuto.txt
kubectl describe configmap config-app
```

**Esito atteso**: tre chiavi: `LIVELLO`, `LINGUA` e `benvenuto.txt`, che contiene la frase del file.

### Passo 2 — La ConfigMap nel Pod, in due modi

Crea `pod-config.yaml`, con un container che legge la ConfigMap come variabili d'ambiente e come file:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: lettore-config
spec:
  containers:
  - name: shell
    image: busybox:1.36
    command: ["sleep", "infinity"]
    envFrom:
    - configMapRef:
        name: config-app
    volumeMounts:
    - name: config
      mountPath: /etc/config
  volumes:
  - name: config
    configMap:
      name: config-app
```

**Comandi**:

```bash
kubectl apply -f pod-config.yaml
kubectl exec lettore-config -- env | grep LIVELLO
kubectl exec lettore-config -- ls /etc/config
kubectl exec lettore-config -- cat /etc/config/LIVELLO; echo
```

**Esito atteso**: la variabile `LIVELLO=info`; nella cartella tre file, uno per chiave.

### Passo 3 — Un Secret

**Comandi**:

```bash
kubectl create secret generic db --from-literal=utente=app --from-literal=password=Corso-2026
kubectl get secret db -o yaml
kubectl get secret db -o jsonpath='{.data.password}' | base64 -d; echo
kubectl describe secret db
```

**Esito atteso**: nello YAML i valori sono codificati in base64; il terzo comando li riporta in chiaro. `describe` mostra solo la lunghezza in byte.

**Annota**: chi può leggere il valore della password, in questo cluster? ______________________

### Passo 4 — Modificare la ConfigMap

**Che cosa fai**: cambi un valore e osservi quando il Pod lo vede, nella variabile e nel file.

**Comandi**:

```bash
kubectl patch configmap config-app -p '{"data":{"LIVELLO":"debug"}}'
kubectl exec lettore-config -- env | grep LIVELLO
kubectl exec lettore-config -- cat /etc/config/LIVELLO; echo
```

Ripeti gli ultimi due comandi dopo un minuto, e ancora dopo due.

**Esito atteso**: la variabile resta `info`. Il file passa a `debug` dopo un intervallo, di solito entro un minuto o due.

**Perché conta**: le variabili d'ambiente si leggono all'avvio del container. Per aggiornarle bisogna ricreare il Pod, per esempio con `kubectl rollout restart` su un Deployment.

**Verifica finale**: dopo la modifica, la variabile resta vecchia e il file del volume si aggiorna.

---

---

# Esercizio 10.1 — Servizi e DNS

**Durata**: 60 minuti, dalle 15:05, con la pausa delle 15:30.
**Obiettivo**: un Service raggiungibile dentro e fuori dal cluster, un nome risolto da due namespace, un guasto trovato con il metodo dei cinque controlli.

Tutti i passi si eseguono su `k8s-cp`, salvo la prova finale del passo 5.

### Passo 1 — Deployment e Service

**Che cosa fai**: crei un'applicazione che risponde con il nome del Pod, e la esponi con un Service ClusterIP.

**Comandi**:

```bash
kubectl create deployment hello --image=nginxdemos/hello:plain-text --replicas=2
kubectl expose deployment hello --port=80
kubectl get svc hello
```

**Esito atteso**: un Service `hello` di tipo `ClusterIP`, con un indirizzo nell'intervallo dei Service, per esempio `10.96.x.x`.

### Passo 2 — Indirizzo ed EndpointSlice

**Comandi**:

```bash
kubectl describe svc hello | grep -E 'Selector|IP:|Endpoints'
kubectl get endpointslices -l kubernetes.io/service-name=hello
kubectl get pods -l app=hello -o wide
```

**Esito atteso**: gli indirizzi nell'EndpointSlice coincidono con quelli dei due Pod.

### Passo 3 — Raggiungere il Service per nome

**Che cosa fai**: avvii un Pod di prova nello stesso namespace e chiami il Service per nome.

**Comandi**:

```bash
kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- sh
```

Dentro il Pod:

```sh
cat /etc/resolv.conf
nslookup hello
for i in 1 2 3 4; do wget -qO- hello | grep 'Server name'; done
exit
```

**Esito atteso**: nel file `resolv.conf` la riga `search` inizia con `corso-g3.svc.cluster.local`. `nslookup` restituisce l'indirizzo del Service. Le quattro risposte mostrano i nomi dei due Pod, alternati in modo casuale.

### Passo 4 — Da un altro namespace

**Comandi**:

```bash
kubectl run prova -n default --rm -it --image=busybox:1.36 --restart=Never -- sh
```

Dentro il Pod:

```sh
nslookup hello
nslookup hello.corso-g3
nslookup hello.corso-g3.svc.cluster.local
exit
```

**Esito atteso**: il primo nome non si risolve, il secondo e il terzo sì.

**Annota**: perché il nome breve fallisce da `default`? ______________________

### Passo 5 — Un NodePort

**Che cosa fai**: crei un secondo Service, di tipo NodePort, con una porta fissa.

**Comandi**:

```bash
kubectl expose deployment hello --name=hello-np --type=NodePort --port=80 $do > svc-hello-np.yaml
```

Nel file, sotto la porta, aggiungi `nodePort: 30090`. Poi:

```bash
kubectl apply -f svc-hello-np.yaml
kubectl get svc hello-np
curl -s http://172.16.90.11:30090 | grep 'Server name'
curl -s http://172.16.90.12:30090 | grep 'Server name'
```

**Esito atteso**: entrambi i nodi rispondono sulla porta 30090, anche se il Pod che risponde può trovarsi sull'altro nodo.

Prova anche dal browser della postazione Windows: `http://172.16.90.11:30090`. La postazione è sulla stessa rete dei nodi.

### Passo 6 — Un guasto da diagnosticare

**Che cosa fai**: il comando seguente introduce un guasto nel Service `hello`. Non leggerlo con attenzione: eseguilo e poi applica il metodo dei cinque controlli.

```bash
kubectl patch svc hello -p '{"spec":{"selector":{"app":"helo"}}}'
```

Ora, come se non sapessi che cosa è cambiato, applica i controlli nell'ordine e annota il primo che fallisce:

| Controllo | Comando | Esito |
|---|---|---|
| 1. Il nome si risolve? | `nslookup hello` da un Pod di prova | ______ |
| 2. Ci sono endpoint? | `kubectl get endpointslices -l kubernetes.io/service-name=hello` | ______ |
| 3. I Pod sono Ready? | `kubectl get pods -l app=hello` | ______ |
| 4. La porta è giusta? | `kubectl get svc hello -o yaml` contro la porta del container | ______ |
| 5. Il Pod risponde? | `curl` all'indirizzo di un Pod, porta 80 | ______ |

Confronta il selector del Service con le label dei Pod:

```bash
kubectl describe svc hello | grep Selector
kubectl get pods --show-labels | grep hello
```

Correggi il guasto:

```bash
kubectl patch svc hello -p '{"spec":{"selector":{"app":"hello"}}}'
kubectl get endpointslices -l kubernetes.io/service-name=hello
```

**Esito atteso**: dopo la correzione, l'EndpointSlice torna a contenere i due indirizzi.

### Passo 7 — La configurazione di CoreDNS

**Comandi**:

```bash
kubectl get deploy,svc -n kube-system -l k8s-app=kube-dns
kubectl get configmap coredns -n kube-system -o yaml | grep -E 'kubernetes|forward'
```

**Esito atteso**: il Deployment `coredns` con due repliche, il Service `kube-dns`, la riga `kubernetes cluster.local ...` e la riga `forward . /etc/resolv.conf`.

**Annota**: l'indirizzo del Service `kube-dns` coincide con il `nameserver` letto al passo 3? ______

### Passo 8 — Un Service headless

**Che cosa fai**: crei un Service senza indirizzo virtuale. Il DNS risponde con gli indirizzi dei singoli Pod.

**Comandi**:

```bash
kubectl create service clusterip hello-headless --clusterip="None" --tcp=80:80 $do > svc-headless.yaml
sed -i 's/app: hello-headless/app: hello/' svc-headless.yaml
kubectl apply -f svc-headless.yaml
kubectl get svc hello hello-headless
kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- nslookup hello-headless
```

**Esito atteso**: `hello-headless` ha `CLUSTER-IP None`. `nslookup` restituisce due indirizzi, quelli dei Pod, mentre `hello` ne restituisce uno solo, quello del Service.

**Perché conta**: i Service headless servono quando il client deve conoscere ogni istanza, come nei database replicati gestiti da uno StatefulSet.

**Verifica finale**: il Service risponde da fuori sulla porta 30090. Hai trovato il guasto al controllo numero ______.

---

---

# Ripasso in stile esame — Giorno 3

**Durata**: 30 minuti: 20 di lavoro, dalle 16:25, e 10 di correzione.
**Obiettivo**: cinque compiti collegati, sugli argomenti del Giorno 2 e di oggi.

Tutti i compiti si svolgono su `k8s-cp`, nel namespace `ripasso-g3`, salvo il compito 5. Il tuo namespace predefinito è `corso-g3`: indica `-n ripasso-g3` in ogni comando. I file di risposta vanno in `~/ripasso`.

```bash
kubectl create namespace ripasso-g3
mkdir -p ~/ripasso
```

I compiti 1, 2 e 3 sono collegati: verifica ciascuno prima di passare al successivo.

### Compito 1 — Un Deployment con risorse

Crea il Deployment `api` con l'immagine `nginx:1.28` e due repliche. Ogni container richiede 50 millicore di CPU e 64 MiB di memoria.

**Controllo**: `kubectl describe deploy api -n ripasso-g3 | grep -A2 Requests` mostra `cpu: 50m` e `memory: 64Mi`; due Pod `Running`.

### Compito 2 — Configurazione come variabili

Crea la ConfigMap `impostazioni` con le chiavi `MODO=prova` e `LIVELLO=3`. I container del Deployment `api` devono ricevere entrambe le chiavi come variabili d'ambiente.

**Controllo**: `kubectl exec deploy/api -n ripasso-g3 -- env | grep -E 'MODO|LIVELLO'` mostra le due variabili.

### Compito 3 — Un Service raggiungibile per nome

Esponi il Deployment `api` con un Service `api` di tipo ClusterIP sulla porta 80. Da un Pod temporaneo con l'immagine `busybox:1.36`, risolvi il nome completo del Service.

**Controllo**: la risoluzione restituisce lo stesso indirizzo che compare in `kubectl get svc api -n ripasso-g3`.

### Compito 4 — Un volume dinamico

Crea la PersistentVolumeClaim `cache` da 100 MiB, con la StorageClass `local-path`, e il Pod `cache` con l'immagine `busybox:1.36` e il comando `sleep 3600`, che la monta nella cartella `/cache`.

**Controllo**: `kubectl get pvc cache -n ripasso-g3` mostra `Bound`; `kubectl exec cache -n ripasso-g3 -- df -h /cache` mostra il volume montato.

### Compito 5 — La release Helm

Scrivi nel file `~/ripasso/helm.txt` il nome, il namespace e la revisione corrente della release installata nell'esercizio 8.1, seguiti dai valori impostati dall'utente per quella release.

**Controllo**: il file contiene una riga con `podinfo` e la revisione, e sotto la sezione `USER-SUPPLIED VALUES`.

### Il tuo risultato

| Compito | Completato |
|---|---|
| 1. Un Deployment con risorse | ☐ |
| 2. Configurazione come variabili | ☐ |
| 3. Un Service raggiungibile per nome | ☐ |
| 4. Un volume dinamico | ☐ |
| 5. La release Helm | ☐ |

A fine correzione cancella il namespace del ripasso: `kubectl delete namespace ripasso-g3`.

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

### A.2 Ripartire da zero con gli esercizi del giorno

Se un esercizio ha lasciato il namespace in uno stato confuso, cancellalo e ricrealo. I PV non appartengono a un namespace: vanno cancellati a parte.

```bash
kubectl delete namespace corso-g3
kubectl delete pv pv-dati
kubectl create namespace corso-g3
```

La cartella `/srv/dati` su `k8s-w1` non viene cancellata: il PV aveva la politica `Retain`.

### A.3 Tornare al namespace predefinito

A fine giornata, oppure per lavorare in un altro namespace:

```bash
kubectl config set-context --current --namespace=default
```

---

---

---

# Appendice B — File completi per il confronto

### B.1 `deployment.yaml` della base (esercizio 8.1, passo 6)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  labels:
    app: negozio
  name: negozio
spec:
  replicas: 1
  selector:
    matchLabels:
      app: negozio
  template:
    metadata:
      labels:
        app: negozio
    spec:
      containers:
      - image: nginx:1.28
        name: nginx
        envFrom:
        - configMapRef:
            name: negozio-config
        resources: {}
```

---

### B.2 `pv-dati.yaml` e `pvc-dati.yaml` (esercizio 9.1, passi 1 e 2)

```yaml
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-dati
spec:
  capacity:
    storage: 1Gi
  accessModes: [ReadWriteOnce]
  storageClassName: manuale
  persistentVolumeReclaimPolicy: Retain
  hostPath:
    path: /srv/dati
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dati
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: manuale
  resources:
    requests:
      storage: 500Mi
```

### B.3 `svc-hello-np.yaml` (esercizio 10.1, passo 5)

```yaml
apiVersion: v1
kind: Service
metadata:
  labels:
    app: hello
  name: hello-np
spec:
  type: NodePort
  selector:
    app: hello
  ports:
  - port: 80
    protocol: TCP
    targetPort: 80
    nodePort: 30090
```

---

# Appendice C — Comandi e messaggi ricorrenti

### C.1 Comandi della giornata

| Che cosa vuoi fare | Comando |
|---|---|
| Leggere i valori di un chart | `helm show values <chart>` |
| Vedere le release | `helm list -A` |
| Vedere i manifesti di un chart | `helm template <nome> <chart>` |
| Vedere il risultato di un overlay | `kubectl kustomize <cartella>` |
| Vedere PV, PVC e classi | `kubectl get pv,pvc,sc` |
| Capire perché una PVC è Pending | `kubectl describe pvc <nome>` |
| Decodificare un Secret | `kubectl get secret <nome> -o jsonpath='{.data.<chiave>}' \| base64 -d` |
| Vedere gli endpoint di un Service | `kubectl get endpointslices -l kubernetes.io/service-name=<nome>` |
| Un Pod di prova per la rete | `kubectl run prova --rm -it --image=busybox:1.36 --restart=Never -- sh` |

### C.2 Messaggi frequenti

| Messaggio | Che cosa significa | Che cosa controllare |
|---|---|---|
| `Error: INSTALLATION FAILED: cannot re-use a name` | Release con lo stesso nome già presente | `helm list -A` |
| PVC `Pending` con classe `local-path` | Attende un Pod | Normale con `WaitForFirstConsumer` |
| PVC `Pending` con classe manuale | Nessun PV compatibile | Classe, modo di accesso, capacità |
| Service senza endpoint | Il selector non trova Pod | Selector del Service e label dei Pod |
| `nslookup` fallisce con il nome breve | Il Pod è in un altro namespace | Usare `nome.namespace` |
