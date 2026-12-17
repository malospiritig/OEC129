# Soluzione del ripasso in stile esame — Giorno 3

Kubernetes for Administrators (CKA) · Corso in 5 giorni

Tutti i comandi si eseguono su `k8s-cp`. I compiti 1-4 lavorano nel namespace `ripasso-g3`: ogni comando porta `-n ripasso-g3`.

## Preparazione

```bash
kubectl create namespace ripasso-g3
mkdir -p ~/ripasso
```

## Compito 1 — Un Deployment con risorse

```bash
kubectl create deployment api --image=nginx:1.28 --replicas=2 -n ripasso-g3
kubectl set resources deploy/api --requests=cpu=50m,memory=64Mi -n ripasso-g3
```

**Controllo**:

```bash
kubectl describe deploy api -n ripasso-g3 | grep -A2 Requests
kubectl get pods -n ripasso-g3
```

**Esito atteso**: `cpu: 50m` e `memory: 64Mi`; due Pod `Running`.

`kubectl create deployment` non ha un'opzione per le risorse: si crea il Deployment e poi si aggiungono le richieste con `kubectl set resources`, come nell'esercizio 7.1. `64Mi` sono mebibyte: `64M` sarebbe un valore diverso.

## Compito 2 — Configurazione come variabili

```bash
kubectl create configmap impostazioni --from-literal=MODO=prova --from-literal=LIVELLO=3 -n ripasso-g3
kubectl set env deploy/api --from=configmap/impostazioni -n ripasso-g3
kubectl rollout status deploy/api -n ripasso-g3
```

**Controllo**:

```bash
kubectl exec deploy/api -n ripasso-g3 -- env | grep -E 'MODO|LIVELLO'
```

**Esito atteso**: `MODO=prova` e `LIVELLO=3`.

`set env` cambia il template e sostituisce i Pod: le variabili si leggono nei Pod nuovi, e `deploy/api` ne sceglie uno corrente.

In alternativa, nel Deployment, sotto il container:

```yaml
        envFrom:
        - configMapRef:
            name: impostazioni
```

## Compito 3 — Un Service raggiungibile per nome

```bash
kubectl expose deploy api --port=80 -n ripasso-g3
kubectl run dns --image=busybox:1.36 --rm -it --restart=Never -n ripasso-g3 -- \
  nslookup api.ripasso-g3.svc.cluster.local
```

**Controllo**:

```bash
kubectl get svc api -n ripasso-g3
```

**Esito atteso**: l'indirizzo restituito da `nslookup` è uguale al `CLUSTER-IP` del Service.

L'errore più frequente è dimenticare `-n ripasso-g3`: Service e Pod di prova finiscono nel namespace predefinito `corso-g3`.

## Compito 4 — Un volume dinamico

File `cache.yaml`:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: cache
  namespace: ripasso-g3
spec:
  accessModes: ["ReadWriteOnce"]
  storageClassName: local-path
  resources:
    requests:
      storage: 100Mi
---
apiVersion: v1
kind: Pod
metadata:
  name: cache
  namespace: ripasso-g3
spec:
  containers:
  - name: cache
    image: busybox:1.36
    command: ["sleep", "3600"]
    volumeMounts:
    - name: cache
      mountPath: /cache
  volumes:
  - name: cache
    persistentVolumeClaim:
      claimName: cache
```

```bash
kubectl apply -f cache.yaml
```

**Controllo**:

```bash
kubectl get pvc cache -n ripasso-g3
kubectl exec cache -n ripasso-g3 -- df -h /cache
```

**Esito atteso**: la PVC è `Bound`; `df` mostra il volume montato in `/cache`.

Prima che il Pod venga collocato la PVC resta `Pending`: la classe `local-path` usa `WaitForFirstConsumer` e crea il volume solo sul nodo scelto per il Pod. Non è un guasto.

## Compito 5 — La release Helm

```bash
helm list -A | grep -E 'NAME|podinfo' > ~/ripasso/helm.txt
helm get values podinfo -n corso-g3 >> ~/ripasso/helm.txt
cat ~/ripasso/helm.txt
```

**Esito atteso**: la riga di intestazione e la riga di `podinfo`, nel namespace `corso-g3`, con la revisione corrente (3, dopo l'aggiornamento e il ritorno alla revisione 1 dell'esercizio 8.1); sotto, la sezione `USER-SUPPLIED VALUES`.

`helm get values` mostra solo i valori impostati dall'utente; con `--all` mostrerebbe anche quelli predefiniti del chart, che il compito non chiede. Il filtro con `grep` tiene nel file solo la release richiesta, se nel cluster ce ne sono altre.

## Pulizia

```bash
kubectl delete namespace ripasso-g3
```
