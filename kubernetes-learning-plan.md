# Learning Kubernetes

A seven-phase, project-based plan for learning **Kubernetes** by building, breaking, and operating one small application platform, `kubelab`, on a local cluster. You start with the API and `kubectl`, add workloads, configuration, storage, networking, and security one layer at a time, then finish by building a cluster from scratch with `kubeadm`, upgrading it, backing it up, and delivering the app through GitOps. Each phase ends with a deliverable committed to this repository, and the finished repository is your own reference for every pattern in this plan.

Written against **Kubernetes v1.37** (released August 26, 2026), the default in kind v0.33.0. **v1.38.0 was released on December 16, 2026**, and this plan stays on 1.37 until kind ships a 1.38 node image; 1.37 is supported until October 28, 2027. Check the [releases page](https://kubernetes.io/releases/) for current patches. Phase 1 has been built and run ([notes](NOTES.md)); the snippets in Phases 2–7 have not been run yet, so check them against the docs as you reach them.

---

## Overview

### The mental model

Almost everything in Kubernetes follows one pattern. If you hold on to it, the rest of the system stops looking like a pile of unrelated objects:

```
you ── kubectl apply ──►  API server  ──►  etcd           (1. STORE desired state as objects)
                              ▲
                              │ watch
                 controllers ─┘                            (2. RECONCILE: compare desired vs actual, act)
                 scheduler    → picks a node for each Pod
                 kubelet      → runs the Pod's containers on its node, reports status back
```

- **Everything is an object in the API.** A Deployment, a Service, a Secret, a Node, even a permission grant: each is a record with `apiVersion`, `kind`, `metadata`, and usually `spec` (what you want) and `status` (what is true). `kubectl` is just an HTTP client for that API.
- **You declare, controllers converge.** You never "start a container". You write a desired state, and a controller loops forever trying to make reality match it. This is why deleting a Pod owned by a Deployment just produces a new Pod.
- **Labels and selectors are the glue.** A Service finds its Pods, a Deployment finds its ReplicaSets, and a NetworkPolicy finds its targets by label selector, not by name. Most "it doesn't route" bugs are selector bugs.
- **Pods are cattle.** They get new names and IPs whenever they are recreated. Anything stable (a name, an IP, storage, identity) comes from another object: a Service, a PersistentVolumeClaim, a StatefulSet, a ServiceAccount.
- **The cluster is a set of pluggable interfaces.** Container runtime (CRI, usually containerd), networking (CNI), storage (CSI), and ingress (Gateway API implementations) are all swappable. Kubernetes itself defines the contracts.

### What changed recently

Many tutorials and courses predate the last few releases, and some of their advice is now wrong. As of December 2026:

| Topic | Current state |
| --- | --- |
| Versions | [v1.37 "Garhwal"](https://kubernetes.io/blog/2026/08/26/kubernetes-v1-37-release/) (August 2026) is this plan's target; [v1.38.0](https://github.com/kubernetes/kubernetes/releases/tag/v1.38.0) followed on December 16, 2026. [v1.36 "Haru"](https://kubernetes.io/blog/2026/04/22/kubernetes-v1-36-release/) shipped April 2026 and [v1.35](https://kubernetes.io/blog/2025/12/17/kubernetes-v1-35-release) in December 2025. 1.34 reached end of life on October 27, 2026 |
| Ingress | [Ingress NGINX was retired on March 24, 2026](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/). The Ingress API still exists, but new work should use the [Gateway API](https://gateway-api.sigs.k8s.io/) (v1.6 graduated TCPRoute and UDPRoute to the Standard channel). Skip tutorials built on `ingress-nginx` |
| Sidecars | Native sidecar containers (`initContainers` with `restartPolicy: Always`) are stable since v1.33. Older "sidecar as a second container" patterns have startup and shutdown ordering bugs |
| Resizing | In-place Pod resource resize (changing CPU/memory without recreating the Pod) is stable since v1.35 |
| cgroup v1 | The kubelet refuses to start on cgroup v1 hosts by default since v1.35 (`failCgroupV1: true`), and support is slated for removal. Use a cgroup v2 host OS |
| Metrics | The `metrics.k8s.io` API (used by `kubectl top` and the HPA) went GA in v1.37 after nine years in beta |
| Output format | **KYAML**, a stricter, less ambiguous YAML dialect, is stable in v1.37: try `kubectl get pod x -o kyaml` |
| Admission | ValidatingAdmissionPolicy (CEL rules, no webhook) is stable, and **MutatingAdmissionPolicy** joined it in v1.36. Pod Security Admission replaced PodSecurityPolicy long ago (removed in v1.25) |
| Deprecations | Service `.spec.externalIPs` is deprecated (removal planned for v1.43), the `gitRepo` volume is permanently disabled (v1.36), kube-proxy `ipvs` mode is deprecated, kube-dns is deprecated in favor of CoreDNS, and `kubectl run -f` is deprecated (all v1.37) |
| Endpoints | The `Endpoints` API is deprecated in favor of **EndpointSlices** (v1.33). Read EndpointSlices when debugging Services |
| Exams | The [CKA](https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/) and [CKAD](https://training.linuxfoundation.org/certification/certified-kubernetes-application-developer-ckad/) are now based on v1.37 |

### The project you will build

`kubelab` runs [podinfo](https://github.com/stefanprodan/podinfo) (a small Go web service built for Kubernetes demos, with health endpoints, Prometheus metrics, and a JSON API) as the front end, backed by Redis for caching and PostgreSQL for state, the way you would run your own service:

| Phase | `kubelab` gains |
| --- | --- |
| 1 | A multi-node kind cluster, a namespace, and imperatively created objects turned into manifests |
| 2 | Deployments with probes, resources, rolling updates, a native sidecar, a Job, and a CronJob |
| 3 | ConfigMaps, Secrets, a PostgreSQL StatefulSet with persistent storage, and backup Jobs |
| 4 | Services, DNS, a Gateway API entry point, and default-deny NetworkPolicies |
| 5 | ServiceAccounts with least-privilege RBAC, restricted Pod Security, hardened securityContexts, and an admission policy |
| 6 | Autoscaling, disruption budgets, scheduling constraints, Prometheus/Grafana, and a troubleshooting runbook |
| 7 | A kubeadm-built cluster, an upgrade, an etcd backup/restore drill, Kustomize overlays, and GitOps delivery |

### Prerequisites

- **Linux and containers:** processes, ports, environment variables, file permissions, and building/running images with Docker. If containers are new, work through a container fundamentals course first: Kubernetes assumes you know what an image and a container are.
- **YAML:** indentation, lists versus maps, and multi-line strings. Every manifest is YAML.
- **Networking basics:** IP addresses, ports, DNS, TCP versus HTTP, and what a load balancer does.
- **A container runtime on your machine:** [Docker Desktop](https://www.docker.com/products/docker-desktop/), [OrbStack](https://orbstack.dev/), or [Colima](https://github.com/abiosoft/colima). All work on Apple Silicon. Give it at least 4 CPUs and 8 GB of RAM.
- **Tools:** `brew install kubectl kind helm kustomize jq yq k9s`. [kind](https://kind.sigs.k8s.io/) v0.33.0 defaults to a Kubernetes 1.37.0 node image. Keep `kubectl` within one minor version of your cluster ([version skew policy](https://kubernetes.io/releases/version-skew-policy/)).
- **For Phase 7:** two or three Linux VMs (Ubuntu 24.04 LTS or Debian 13, arm64 on Apple Silicon) via [Multipass](https://canonical.com/multipass), [Lima](https://lima-vm.io/), UTM, or a cheap cloud provider.

### Suggested pace

At 5–8 hours a week, each phase takes one to two weeks, so the plan takes 8–12 weeks. Phases 4 (networking) and 6 (operations and troubleshooting) usually need the most time. If you already deploy apps to a managed cluster, skim Phases 1–2 and start at Phase 3.

---

## Phase 1 — The API, kubectl, and Your First Cluster

**Goal:** be able to create a cluster, explore the API, and move fluently between imperative commands and declarative manifests.

Read [Kubernetes Components](https://kubernetes.io/docs/concepts/overview/components/), [Objects in Kubernetes](https://kubernetes.io/docs/concepts/overview/working-with-objects/), and the [kubectl quick reference](https://kubernetes.io/docs/reference/kubectl/quick-reference/) first. If you want a guided warm-up, do the [Kubernetes Basics tutorial](https://kubernetes.io/docs/tutorials/kubernetes-basics/).

```yaml
# kind/cluster.yaml: one control-plane node and two workers
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: kubelab
nodes:
  - role: control-plane
  - role: worker
  - role: worker
```

```bash
kind create cluster --config kind/cluster.yaml
kubectl cluster-info
kubectl get nodes -o wide
kubectl get pods -n kube-system          # the control plane itself runs as Pods here

# Explore the API before you write anything
kubectl api-resources | less             # every kind the server knows, with short names
kubectl explain deployment.spec.strategy --recursive
kubectl get --raw /apis | jq '.groups[].name'

# Imperative first: fast, but leaves nothing to review
kubectl create namespace kubelab
kubectl config set-context --current --namespace=kubelab
kubectl create deployment web --image=ghcr.io/stefanprodan/podinfo:6.16.0 --replicas=2
kubectl get deploy,rs,pods --show-labels

# Generate a manifest instead of creating the object (the exam-speed trick)
kubectl create deployment web --image=ghcr.io/stefanprodan/podinfo:6.16.0 \
  --dry-run=client -o yaml > manifests/web-deployment.yaml

# Declarative: the file is the source of truth
kubectl delete deployment web
kubectl apply -f manifests/ --server-side
kubectl diff -f manifests/               # what would change, before you apply
```

Then poke the reconciliation loop deliberately:

```bash
kubectl delete pod -l app=web            # watch new Pods appear: the ReplicaSet reconciles
kubectl get events --sort-by=.lastTimestamp
# who owns which fields (hidden unless you ask for them)
kubectl get deploy web -o yaml --show-managed-fields | yq '.metadata.managedFields'
```

**Concepts to internalize now:**

- **Namespaces scope names, not security.** Two teams can each have a `web` Service in different namespaces, but namespaces alone do not isolate network traffic or permissions. Phases 4 and 5 add that.
- **`kubectl apply` is declarative; `create`, `edit`, `scale`, and `set` are imperative.** Mixing them on the same object causes drift. Use imperative commands to generate YAML, then apply the YAML.
- **Server-side apply tracks field ownership.** `managedFields` records which manager (you, a controller, Helm, Argo CD) set each field. Conflicts are a feature: they stop two tools silently fighting.
- **Ownership chains:** Deployment → ReplicaSet → Pod, linked by `ownerReferences`. Deleting an owner garbage-collects its dependents.
- **kubeconfig** holds clusters, users, and contexts. Know `kubectl config get-contexts`, `use-context`, and how to point at a file with `--kubeconfig` or `KUBECONFIG`. Never commit a kubeconfig.
- **Pin image tags** (or digests) from day one. `:latest` makes rollouts and rollbacks meaningless.

**Deliverable:** this repository with `kind/cluster.yaml`, `manifests/web-deployment.yaml`, a `Makefile` or script that recreates the cluster from nothing, and a `NOTES.md` explaining in your own words the control loop, what `managedFields` showed you, and what happened when you deleted a Pod.

---

## Phase 2 — Workloads: Pods, Deployments, and Friends

**Goal:** run the application properly: health-checked, resource-bounded, safely rolled out, and with the right controller for each kind of work.

Read [Pods](https://kubernetes.io/docs/concepts/workloads/pods/), [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/), [Configure liveness, readiness, and startup probes](https://kubernetes.io/docs/tasks/configure-pod-container/configure-liveness-readiness-startup-probes/), and [Sidecar containers](https://kubernetes.io/docs/concepts/workloads/pods/sidecar-containers/).

```yaml
# manifests/web-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  labels: { app.kubernetes.io/name: web, app.kubernetes.io/part-of: kubelab }
spec:
  replicas: 3
  revisionHistoryLimit: 5
  strategy:
    type: RollingUpdate
    rollingUpdate: { maxSurge: 1, maxUnavailable: 0 }
  selector:
    matchLabels: { app.kubernetes.io/name: web }      # immutable after creation: keep it minimal
  template:
    metadata:
      labels: { app.kubernetes.io/name: web, app.kubernetes.io/part-of: kubelab }
    spec:
      terminationGracePeriodSeconds: 30
      initContainers:
        - name: log-shipper                            # native sidecar: starts first, stops last
          image: busybox:1.37
          restartPolicy: Always
          command: ["sh", "-c", "tail -F /logs/app.log 2>/dev/null || sleep infinity"]
          volumeMounts: [{ name: logs, mountPath: /logs }]
      containers:
        - name: podinfo
          image: ghcr.io/stefanprodan/podinfo:6.16.0
          ports: [{ name: http, containerPort: 9898 }]
          resources:
            requests: { cpu: 50m, memory: 64Mi }
            limits:   { memory: 128Mi }                # memory limit yes; CPU limit is a debate (see below)
          startupProbe:
            httpGet: { path: /healthz, port: http }
            failureThreshold: 30
            periodSeconds: 2
          readinessProbe:
            httpGet: { path: /readyz, port: http }
            periodSeconds: 5
          livenessProbe:
            httpGet: { path: /healthz, port: http }
            periodSeconds: 10
          volumeMounts: [{ name: logs, mountPath: /logs }]
      volumes:
        - name: logs
          emptyDir: {}
```

```bash
kubectl apply -f manifests/
kubectl rollout status deploy/web

# Roll out a new version and watch the strategy work
kubectl set image deploy/web podinfo=ghcr.io/stefanprodan/podinfo:6.17.0
kubectl get rs -w
kubectl rollout history deploy/web
kubectl rollout undo deploy/web

# Break it on purpose: a bad image never becomes Ready, so maxUnavailable: 0 protects you
kubectl set image deploy/web podinfo=ghcr.io/stefanprodan/podinfo:does-not-exist
kubectl get pods                         # ImagePullBackOff on the new Pod, old Pods still serving
kubectl rollout undo deploy/web
```

Then add the other controllers:

- A **Job** that runs a one-off task to completion (`backoffLimit`, `activeDeadlineSeconds`, `ttlSecondsAfterFinished`).
- A **CronJob** that runs every 5 minutes and curls the app's `/version` endpoint (`concurrencyPolicy: Forbid`, `timeZone`, history limits).
- A **DaemonSet** that runs one Pod per node, and notice it skips the control-plane node until you add a toleration.

**Concepts to internalize now:**

- **The three probes do different jobs.** Startup gates the other two while the app boots. Readiness removes a Pod from Service endpoints without killing it. Liveness restarts the container, so a liveness probe that checks a database will restart every Pod when the database blips. Keep liveness cheap and local.
- **Requests drive scheduling; limits drive enforcement.** Exceeding a memory limit gets the container OOMKilled. Exceeding a CPU limit throttles it. Many teams set memory limits but omit CPU limits to avoid throttling. Understand the trade-off before you choose.
- **QoS classes** (Guaranteed, Burstable, BestEffort) come from your requests and limits, and decide eviction order under node pressure.
- **Graceful shutdown:** on deletion, the Pod gets `SIGTERM`, is removed from endpoints, and has `terminationGracePeriodSeconds` to exit before `SIGKILL`. Apps must handle `SIGTERM`. A `preStop` sleep of a few seconds covers the endpoint-removal race.
- **Pick the right controller:** Deployment for stateless replicas, StatefulSet for stable identity and storage (Phase 3), DaemonSet for per-node agents, Job/CronJob for run-to-completion work. A bare Pod is only for experiments.
- **Use the [recommended labels](https://kubernetes.io/docs/concepts/overview/working-with-objects/common-labels/)** (`app.kubernetes.io/*`) so tools and teammates can query consistently.

**Deliverable:** manifests for the Deployment, Job, CronJob, and DaemonSet, plus a `NOTES.md` section recording one failed rollout you caused, what `kubectl describe` and events told you, and how you recovered.

---

## Phase 3 — Configuration, Secrets, and Storage

**Goal:** separate configuration from images, handle secrets responsibly, and run a stateful database that survives Pod and node loss.

Read [ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/), [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) and [Good practices for Kubernetes Secrets](https://kubernetes.io/docs/concepts/security/secrets-good-practices/), [Persistent Volumes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/), and [StatefulSets](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/).

```bash
# Config from literals and files; secrets never typed into a manifest in git
kubectl create configmap web-config --from-literal=PODINFO_UI_MESSAGE="hello from kubelab" \
  --dry-run=client -o yaml > manifests/web-config.yaml
kubectl create secret generic pg-auth \
  --from-literal=POSTGRES_USER=kubelab --from-literal=POSTGRES_PASSWORD="$(openssl rand -base64 24)"

kubectl get secret pg-auth -o jsonpath='{.data.POSTGRES_PASSWORD}' | base64 -d   # base64 is NOT encryption
kubectl get storageclass                 # kind ships a local-path provisioner as the default
```

```yaml
# manifests/postgres.yaml (abridged): a headless Service plus a StatefulSet
apiVersion: v1
kind: Service
metadata: { name: postgres }
spec:
  clusterIP: None                        # headless: gives postgres-0.postgres a stable DNS name
  selector: { app.kubernetes.io/name: postgres }
  ports: [{ name: pg, port: 5432 }]
---
apiVersion: apps/v1
kind: StatefulSet
metadata: { name: postgres }
spec:
  serviceName: postgres
  replicas: 1
  selector: { matchLabels: { app.kubernetes.io/name: postgres } }
  template:
    metadata: { labels: { app.kubernetes.io/name: postgres } }
    spec:
      containers:
        - name: postgres
          image: postgres:18
          envFrom: [{ secretRef: { name: pg-auth } }]
          env: [{ name: PGDATA, value: /var/lib/postgresql/data/pgdata }]
          ports: [{ name: pg, containerPort: 5432 }]
          readinessProbe:
            exec: { command: ["pg_isready", "-U", "kubelab"] }
          volumeMounts: [{ name: data, mountPath: /var/lib/postgresql/data }]
  volumeClaimTemplates:
    - metadata: { name: data }
      spec:
        accessModes: [ReadWriteOnce]
        resources: { requests: { storage: 1Gi } }
```

Then prove persistence and plan for failure:

```bash
kubectl exec -it postgres-0 -- psql -U kubelab -c "create table t(x int); insert into t values (42);"
kubectl delete pod postgres-0            # same name, same PVC, same data comes back
kubectl exec -it postgres-0 -- psql -U kubelab -c "select * from t;"
kubectl get pvc,pv
```

Add a CronJob that runs `pg_dump` to a second PVC, and practise a restore into a fresh database. Add Redis as a Deployment (cache, no persistence) and wire podinfo to it with `PODINFO_CACHE_SERVER`.

**Concepts to internalize now:**

- **ConfigMaps and Secrets are consumed as env vars or files.** Env vars are fixed at container start. Mounted files update in place (eventually), unless you use `subPath`. Restart workloads on config change, for example with a checksum annotation or `kubectl rollout restart`.
- **Secrets are only base64-encoded by default.** Real protection comes from RBAC on Secrets, [encryption at rest](https://kubernetes.io/docs/tasks/administer-cluster/encrypt-data/) in etcd (Phase 7), and keeping plaintext out of git with [External Secrets Operator](https://external-secrets.io/), [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets), or SOPS.
- **PV, PVC, and StorageClass:** a PVC is a request, a PV is the provisioned volume, and a StorageClass tells a CSI driver how to provision it dynamically. `reclaimPolicy: Delete` destroys data when the PVC goes, so production classes often use `Retain`.
- **Access modes describe node attachment, not Pod count.** `ReadWriteOnce` means one node; `ReadWriteOncePod` means exactly one Pod.
- **StatefulSets give ordinal names, stable DNS, and per-replica PVCs**, but they do not make a database highly available. Replication, failover, and backups are the database's job, which is why operators like [CloudNativePG](https://cloudnative-pg.io/) exist. Run one in "Beyond the Plan".
- **Deleting a StatefulSet does not delete its PVCs** unless you set `persistentVolumeClaimRetentionPolicy`. That is deliberate.

**Deliverable:** a working PostgreSQL StatefulSet, a backup CronJob, a documented restore procedure you have actually performed, and no plaintext secrets anywhere in the repository (add a `.gitignore` and a short "how secrets get into this cluster" section to `NOTES.md`).

---

## Phase 4 — Networking: Services, DNS, Gateway API, and NetworkPolicy

**Goal:** understand how traffic reaches a Pod from inside and outside the cluster, and lock down traffic between workloads.

Read [Services](https://kubernetes.io/docs/concepts/services-networking/service/), [DNS for Services and Pods](https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/), the [Gateway API introduction](https://gateway-api.sigs.k8s.io/docs), and [Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/).

```bash
kubectl expose deploy web --port=80 --target-port=http --name=web
kubectl get svc,endpointslices -l kubernetes.io/service-name=web

# Debug from inside the cluster with a throwaway Pod
kubectl run tmp --rm -it --image=nicolaka/netshoot -- bash
#   dig web.kubelab.svc.cluster.local
#   curl -s web/version
#   curl -s web.kubelab                 # short names work within and across namespaces
#   cat /etc/resolv.conf                # search domains and ndots explain "why is DNS slow"
```

Now expose `web` outside the cluster through the Gateway API. Install an implementation such as [Envoy Gateway](https://gateway.envoyproxy.io/docs/) (follow its quickstart with Helm), then:

```yaml
# manifests/gateway.yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata: { name: kubelab }
spec:
  gatewayClassName: eg
  listeners:
    - name: http
      protocol: HTTP
      port: 80
      allowedRoutes: { namespaces: { from: Same } }
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: { name: web }
spec:
  parentRefs: [{ name: kubelab }]
  hostnames: ["kubelab.localhost"]
  rules:
    - matches: [{ path: { type: PathPrefix, value: / } }]
      backendRefs: [{ name: web, port: 80 }]
```

On kind, a `LoadBalancer` Service stays `<pending>` unless you run [cloud-provider-kind](https://github.com/kubernetes-sigs/cloud-provider-kind), so either run it or `kubectl port-forward` to the Gateway's Service and `curl -H 'Host: kubelab.localhost' localhost:8080/`. Try a weighted canary: a second `web-v2` Deployment and Service, and `backendRefs` weights of 90/10.

Finally, default-deny and open only what is needed:

```yaml
# manifests/netpol.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: default-deny }
spec:
  podSelector: {}                         # every Pod in the namespace
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: allow-dns-egress }
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
    - to: [{ namespaceSelector: { matchLabels: { kubernetes.io/metadata.name: kube-system } } }]
      ports: [{ port: 53, protocol: UDP }, { port: 53, protocol: TCP }]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: web-to-postgres }
spec:
  podSelector: { matchLabels: { app.kubernetes.io/name: postgres } }
  policyTypes: [Ingress]
  ingress:
    - from: [{ podSelector: { matchLabels: { app.kubernetes.io/name: web } } }]
      ports: [{ port: 5432 }]
```

You will also need rules for web's egress to Postgres and Redis and for the Gateway's ingress to web. Write them, then **test the deny**: a `netshoot` Pod without the right labels must fail to reach Postgres. A NetworkPolicy you have not seen block traffic is a NetworkPolicy you have not tested.

**Concepts to internalize now:**

- **Service types build on each other:** ClusterIP (internal virtual IP) → NodePort (plus a port on every node) → LoadBalancer (plus a cloud load balancer). Headless Services (`clusterIP: None`) skip the virtual IP and return Pod IPs from DNS.
- **kube-proxy (iptables or nftables mode) or an eBPF CNI like Cilium** turns Services into packet rules on each node. `ipvs` mode is deprecated as of v1.37.
- **A Service with no endpoints is a selector or readiness problem.** Check `kubectl get endpointslices` first, every time.
- **Gateway API splits roles:** infrastructure owners run the GatewayClass and Gateway; app teams attach HTTPRoutes. That role split, plus first-class header matching, weighting, and cross-namespace rules with ReferenceGrant, is why it replaced Ingress annotations.
- **NetworkPolicy is enforced by the CNI, not by Kubernetes.** On a CNI that does not implement it, policies are silently ignored. kind's default kindnetd enforces them; managed clusters vary. Calico and Cilium add richer cluster-wide and L7 policies.
- **Policies are additive allow-lists.** Once any policy selects a Pod for a direction, everything not explicitly allowed in that direction is denied. Remember DNS egress, or nothing resolves.

**Deliverable:** `web` reachable through a Gateway with a working 90/10 canary route, default-deny NetworkPolicies with explicit allows, and a `NOTES.md` diagram (ASCII is fine) tracing a request from your laptop to a podinfo container and on to Postgres, naming every object and component it passes through.

---

## Phase 5 — Security: Identity, RBAC, Pod Security, and Admission

**Goal:** make every workload and person run with the least privilege they need, and enforce that with policy instead of hope.

Read [Controlling Access to the Kubernetes API](https://kubernetes.io/docs/concepts/security/controlling-access/), [Using RBAC Authorization](https://kubernetes.io/docs/reference/access-authn-authz/rbac/), [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/), and the [Kubernetes security checklist](https://kubernetes.io/docs/concepts/security/security-checklist/).

```bash
# Enforce the "restricted" Pod Security Standard on the namespace
kubectl label ns kubelab \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/warn=restricted --overwrite
kubectl rollout restart deploy/web       # watch the warnings: fix every one

# A dedicated identity per workload, with no API token unless it needs one
kubectl create serviceaccount web
kubectl create serviceaccount reader

# A namespaced, read-only role for a CI or on-call identity
kubectl create role pod-reader --verb=get,list,watch --resource=pods,pods/log
kubectl create rolebinding reader-pods --role=pod-reader --serviceaccount=kubelab:reader

# Test permissions without guessing
kubectl auth can-i list pods --as=system:serviceaccount:kubelab:reader      # yes
kubectl auth can-i get secrets --as=system:serviceaccount:kubelab:reader    # no
kubectl auth can-i --list --as=system:serviceaccount:kubelab:reader
```

Harden the podinfo container to pass `restricted`:

```yaml
# in the Pod template
spec:
  serviceAccountName: web
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    seccompProfile: { type: RuntimeDefault }
  containers:
    - name: podinfo
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities: { drop: [ALL] }
```

Then write a **ValidatingAdmissionPolicy** that rejects any Deployment in `kubelab` whose containers use a `:latest` tag or no tag, bind it with a ValidatingAdmissionPolicyBinding, and prove it rejects a bad manifest. Optionally scan your manifests and running images with [Trivy](https://trivy.dev/) or [Kubescape](https://kubescape.io/).

**Concepts to internalize now:**

- **Every request is authenticated, authorized, then admitted.** Authentication says who you are (certificates, OIDC tokens, ServiceAccount tokens). Authorization (RBAC) says what you may do. Admission (built-in plugins, policies, webhooks) can reject or mutate the object.
- **Kubernetes has no user objects.** Humans come from certificates or an external OIDC identity provider. ServiceAccounts are for workloads. Their tokens are short-lived and audience-bound when projected; avoid long-lived token Secrets.
- **RBAC is additive only:** there are no deny rules. Role/RoleBinding are namespaced; ClusterRole/ClusterRoleBinding are cluster-wide. A ClusterRole bound with a RoleBinding is a handy way to reuse a role in one namespace.
- **Dangerous verbs and resources:** `get`/`list` on Secrets, `create` on Pods (it can mount any Secret or ServiceAccount in the namespace), `escalate`, `bind`, `impersonate`, and `nodes/proxy`. Audit for them.
- **Pod Security Admission has three levels** (privileged, baseline, restricted) and three modes (enforce, audit, warn) set by namespace labels. Aim for `restricted` everywhere apps run.
- **CEL admission policies** (Validating and, since v1.36, Mutating) run in the API server: no webhook to deploy, scale, or have fail open. Reach for Kyverno or OPA Gatekeeper when you need policy libraries, reporting, or image verification.
- **Supply chain matters too:** pin images by digest, scan them, and verify signatures (Sigstore/cosign) at admission for production.

**Deliverable:** every `kubelab` workload running under its own ServiceAccount with a restricted Pod Security label on the namespace and zero warnings, a reader role tested with `kubectl auth can-i`, a working admission policy with a captured rejection message in `NOTES.md`, and a short threat model listing the three worst things an attacker with a shell in the podinfo container could still do.

---

## Phase 6 — Scheduling, Scaling, Observability, and Troubleshooting

**Goal:** keep the app available under load and disruption, see what the cluster is doing, and diagnose failures quickly and systematically.

Read [Assigning Pods to Nodes](https://kubernetes.io/docs/concepts/scheduling-eviction/assign-pod-node/), [Horizontal Pod Autoscaling](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/), [Disruptions](https://kubernetes.io/docs/concepts/workloads/pods/disruptions/), and [Troubleshooting Applications](https://kubernetes.io/docs/tasks/debug/debug-application/).

```bash
# metrics-server provides metrics.k8s.io for kubectl top and the HPA (kind needs insecure kubelet TLS)
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
helm upgrade --install metrics-server metrics-server/metrics-server -n kube-system \
  --set 'args={--kubelet-insecure-tls}'
kubectl top nodes; kubectl top pods

# Autoscale on CPU, then generate load and watch it react
kubectl autoscale deploy web --min=3 --max=10 --cpu-percent=70
kubectl run load --rm -it --image=busybox:1.37 -- sh -c 'while true; do wget -qO- http://web >/dev/null; done'
kubectl get hpa web -w

# Resize a running Pod's CPU without restarting it (stable since v1.35)
kubectl patch pod <web-pod> --subresource resize -p \
  '{"spec":{"containers":[{"name":"podinfo","resources":{"requests":{"cpu":"100m"}}}]}}'

# Protect availability during voluntary disruption, then drain a node
kubectl create pdb web --selector=app.kubernetes.io/name=web --min-available=2
kubectl drain kubelab-worker --ignore-daemonsets --delete-emptydir-data
kubectl uncordon kubelab-worker
```

Add `topologySpreadConstraints` so web replicas spread across nodes, taint one worker (`kubectl taint node kubelab-worker2 dedicated=db:NoSchedule`) and pin Postgres to it with a toleration and node affinity, and set a namespace **ResourceQuota** and **LimitRange**.

Install observability with [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack): add a ServiceMonitor for podinfo's `/metrics`, open the built-in Grafana dashboards, and write one alert (for example, Pod restarts above 3 in 10 minutes).

Then run **failure drills**. Have a friend (or a script) break one thing at a time and diagnose it from symptoms only:

| Symptom | Usual suspects |
| --- | --- |
| `Pending` | Insufficient requests capacity, taints without tolerations, unbound PVC, affinity that matches nothing, quota exceeded |
| `ImagePullBackOff` | Typo in image or tag, private registry without `imagePullSecrets`, rate limits |
| `CrashLoopBackOff` | App error (read `logs --previous`), bad config or missing Secret, liveness probe too aggressive, OOMKilled |
| Running but not Ready | Readiness probe path or port wrong, dependency down |
| Service returns nothing | Selector mismatch (empty EndpointSlices), wrong `targetPort`, NetworkPolicy |
| Node `NotReady` | kubelet stopped, container runtime down, disk or memory pressure, CNI broken |

```bash
# The troubleshooting toolkit
kubectl describe pod <p>                 # events at the bottom answer most questions
kubectl logs <p> -c <container> --previous
kubectl get events -A --sort-by=.lastTimestamp | tail -30
kubectl debug -it <p> --image=nicolaka/netshoot --target=podinfo   # ephemeral container in the Pod
kubectl debug node/kubelab-worker -it --image=busybox:1.37         # shell on the node (host at /host)
docker exec -it kubelab-worker crictl ps                           # kind nodes are containers
docker exec -it kubelab-worker journalctl -u kubelet --no-pager | tail -50
```

**Concepts to internalize now:**

- **The scheduler filters, then scores.** Requests (not usage), taints and tolerations, node and Pod affinity, and topology spread decide placement. `kubectl describe` on a Pending Pod tells you which filter failed.
- **Taints repel, tolerations permit, affinity attracts.** A toleration alone does not pull a Pod onto a node; pair it with node affinity to dedicate nodes.
- **The HPA needs requests to compute utilization** and a metrics source. Scale on CPU, memory, or custom metrics; KEDA scales on events (queues, cron) and to zero. The cluster autoscaler or Karpenter adds nodes when Pods stay Pending.
- **PodDisruptionBudgets only limit voluntary disruptions** (drains, upgrades, autoscaler scale-down), not crashes or node failures. A PDB that allows zero disruptions blocks node maintenance forever.
- **Observability has three signals:** metrics (Prometheus), logs (Loki, or your platform's log pipeline), and traces (OpenTelemetry). Start with metrics and alerts on symptoms users feel.
- **Troubleshoot top-down and in order:** object status → events → logs → endpoints → network path → node. Write down what you ruled out.

**Deliverable:** an HPA that you have seen scale up and down, a PDB that you watched constrain a drain, Prometheus and Grafana with a podinfo dashboard and one alert, and a `RUNBOOK.md` with your diagnosis steps for each failure in the table above, written from drills you actually ran.

---

## Phase 7 — Cluster Operations and Delivery

**Goal:** build and maintain a real cluster the hard way, and deliver `kubelab` to it reproducibly from git.

Read [Creating a cluster with kubeadm](https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/), [Upgrading kubeadm clusters](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/), and [Operating etcd clusters](https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/).

**Build a cluster with kubeadm** on two or three VMs, one minor version behind current (1.36), so you can upgrade it:

1. On every node: disable swap (or configure the kubelet for it), load `overlay` and `br_netfilter`, set the sysctls, install **containerd** with the systemd cgroup driver on a cgroup v2 OS, and install `kubeadm`, `kubelet`, and `kubectl` from the [pkgs.k8s.io](https://kubernetes.io/blog/2023/08/15/pkgs-k8s-io-introduction/) repository pinned to 1.36.
2. `kubeadm init --pod-network-cidr=10.244.0.0/16` on the control plane, then copy `/etc/kubernetes/admin.conf` to your kubeconfig.
3. Install a CNI (Calico or Cilium), then `kubeadm join` the workers with the printed token.
4. Explore what kubeadm built: static Pod manifests in `/etc/kubernetes/manifests`, certificates in `/etc/kubernetes/pki` (`kubeadm certs check-expiration`), and the kubelet config.

**Back up and restore etcd**, and do it before you need it:

```bash
# On the control plane (paths are kubeadm defaults)
sudo ETCDCTL_API=3 etcdctl snapshot save /var/backups/etcd-$(date +%F).db \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key
sudo etcdutl snapshot status /var/backups/etcd-$(date +%F).db -w table
```

Delete the `kubelab` namespace, restore the snapshot with `etcdutl snapshot restore` into a new data directory, point the etcd static Pod at it, and confirm the namespace is back. Then turn on **encryption at rest** for Secrets with an `EncryptionConfiguration` and verify a new Secret is unreadable in etcd.

**Upgrade the cluster from 1.36 to 1.37:** upgrade kubeadm, run `kubeadm upgrade plan` and `kubeadm upgrade apply` on the control plane, then drain, upgrade, and uncordon each node's kubelet one at a time while `web` keeps serving. Before upgrading anything real, read the release's deprecation notes and check for removed APIs with a tool such as [Pluto](https://github.com/FairwindsOps/pluto) or [kubent](https://github.com/doitintl/kube-no-trouble).

**Deliver from git.** Restructure the repository with [Kustomize](https://kubectl.docs.kubernetes.io/references/kustomize/) (built into `kubectl apply -k`):

```
kubelab/
├── base/                    # the manifests from Phases 2–6
│   └── kustomization.yaml
└── overlays/
    ├── dev/                 # 1 replica, kind cluster
    │   └── kustomization.yaml
    └── prod/                # 3+ replicas, PDB, stricter resources, kubeadm cluster
        └── kustomization.yaml
```

Then install [Argo CD](https://argo-cd.readthedocs.io/) or [Flux](https://fluxcd.io/flux/), point it at `overlays/prod`, and change `kubelab` only by committing to git. Use Helm to install third-party components (Envoy Gateway, kube-prometheus-stack, metrics-server) through the same GitOps tool.

**Concepts to internalize now:**

- **The control plane is just Pods and processes you can inspect.** kubeadm runs the API server, controller manager, scheduler, and etcd as static Pods managed directly by the kubelet. As of v1.37, static Pods can no longer reference ConfigMaps or Secrets.
- **etcd is the cluster.** Everything else can be rebuilt from it. Back it up on a schedule, store the snapshots off the node, and test restores.
- **Upgrade one minor version at a time, control plane first.** The kubelet may lag the API server by up to three minor versions, but never lead it. Every minor version gets about 14 months of patches, so plan two or three upgrades a year.
- **Certificates expire.** kubeadm certificates last a year and are renewed by `kubeadm upgrade`; a cluster that is never upgraded will eventually lock you out.
- **Managed Kubernetes (EKS, AKS, GKE) runs the control plane for you**, but you still own upgrades, node pools, add-ons, RBAC, networking choices, and everything inside the cluster. Everything in Phases 1–6 transfers directly.
- **GitOps makes git the source of truth:** a controller in the cluster pulls and reconciles, so drift is visible and rollback is `git revert`. No one needs cluster-admin credentials on their laptop to deploy.

**Deliverable:** a kubeadm cluster you built, upgraded from 1.36 to 1.37 without taking `web` down, and restored from an etcd snapshot, with each procedure written up in `RUNBOOK.md`; plus `kubelab` deployed to it through Argo CD or Flux from Kustomize overlays, with one change shipped and one rolled back purely through git.

---

## Beyond the Plan

- **Certification.** The [CKA](https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/) (Troubleshooting 30%, Cluster Architecture/Installation/Configuration 25%, Services & Networking 20%, Workloads & Scheduling 15%, Storage 10%) maps to Phases 1–4, 6, and 7. The [CKAD](https://training.linuxfoundation.org/certification/certified-kubernetes-application-developer-ckad/) (Environment, Configuration & Security 25%, Design & Build 20%, Deployment 20%, Services & Networking 20%, Observability & Maintenance 15%) maps to Phases 1–6. Both are two-hour, hands-on exams based on v1.37, priced at $445 for the exam alone. The [CKS](https://training.linuxfoundation.org/certification/certified-kubernetes-security-specialist/) follows naturally from Phase 5 and requires an active CKA. The [CNCF curriculum repository](https://github.com/cncf/curriculum) has the authoritative domain lists. Practise speed: imperative generation with `--dry-run=client -o yaml`, `kubectl explain`, and the docs (which you may use during the exam).
- **Kubernetes the Hard Way.** Kelsey Hightower's [Kubernetes the Hard Way](https://github.com/kelseyhightower/kubernetes-the-hard-way) builds a cluster with no installer at all, from certificates up. It removes the last bit of magic left after kubeadm.
- **Run an operator.** Install [CloudNativePG](https://cloudnative-pg.io/) and replace your hand-written Postgres StatefulSet with a replicated cluster that does failover and backups to object storage. Then read the [Operator pattern](https://kubernetes.io/docs/concepts/extend-kubernetes/operator/) docs and write a tiny controller with [Kubebuilder](https://book.kubebuilder.io/) to see how CRDs and reconcilers work from the inside.
- **eBPF networking.** Replace kube-proxy with [Cilium](https://docs.cilium.io/), and use Hubble to watch flows and dropped packets from your NetworkPolicies.
- **A managed cluster.** Recreate `kubelab` on EKS, AKS, or GKE with Terraform, and note what you no longer manage and what you still do (IAM-to-RBAC mapping, load balancer controllers, storage classes, upgrade windows).
- **Dynamic Resource Allocation.** DRA, the newer way to request GPUs and other devices, gained many stable features in v1.36 and v1.37. Read up on it if you will run AI/ML workloads.

---

## Best Practices

- **Keep everything declarative and in git.** Generate YAML imperatively if you like, but apply files, review diffs (`kubectl diff`), and let a GitOps controller reconcile production.
- **Set requests on every container and memory limits on most.** Without requests the scheduler is guessing and the HPA cannot work.
- **Give every workload all three concerns:** probes that reflect real health, graceful `SIGTERM` handling, and at least two replicas with a PDB and topology spread if it must stay up.
- **Pin images by tag and preferably digest, scan them, and never use `:latest`.**
- **Least privilege by default:** one ServiceAccount per workload, `automountServiceAccountToken: false` unless needed, namespaced Roles over ClusterRoles, `restricted` Pod Security, and no one using cluster-admin day to day.
- **Default-deny network traffic** per namespace, then allow explicitly, and test that the deny works.
- **Keep secrets out of git** with External Secrets, Sealed Secrets, or SOPS, and enable encryption at rest.
- **Use namespaces with ResourceQuotas and LimitRanges** to bound blast radius and noisy neighbors.
- **Back up etcd (or rely on your provider) and your persistent volumes, and rehearse restores.** An untested backup is a hope.
- **Stay within the supported versions.** Upgrade at least every few months, one minor version at a time, after checking for deprecated APIs.
- **Use the Gateway API for new north-south traffic**, not Ingress annotations or retired controllers.
- **Label consistently** with the `app.kubernetes.io/*` recommended labels so that selectors, dashboards, and cost tools all agree.

---

## Tools & Resources

### Official documentation

- [Kubernetes documentation](https://kubernetes.io/docs/home/): [Concepts](https://kubernetes.io/docs/concepts/), [Tasks](https://kubernetes.io/docs/tasks/), and [Tutorials](https://kubernetes.io/docs/tutorials/)
- [kubectl reference](https://kubernetes.io/docs/reference/kubectl/) and [quick reference](https://kubernetes.io/docs/reference/kubectl/quick-reference/)
- [API reference](https://kubernetes.io/docs/reference/kubernetes-api/), or `kubectl explain` offline
- [Releases and support periods](https://kubernetes.io/releases/), [version skew policy](https://kubernetes.io/releases/version-skew-policy/), and the [deprecated API migration guide](https://kubernetes.io/docs/reference/using-api/deprecation-guide/)
- [Kubernetes blog](https://kubernetes.io/blog/): release announcements, "sneak peek" posts on upcoming removals, and deep dives
- [Gateway API documentation](https://gateway-api.sigs.k8s.io/docs)

### Local clusters and CLI tools

- [kind](https://kind.sigs.k8s.io/): multi-node clusters in containers (used throughout this plan), with [cloud-provider-kind](https://github.com/kubernetes-sigs/cloud-provider-kind) for LoadBalancer Services
- [k3d](https://k3d.io/), [minikube](https://minikube.sigs.k8s.io/), and OrbStack's built-in Kubernetes as alternatives
- [k9s](https://k9scli.io/): terminal UI for navigating a cluster
- [kubectx and kubens](https://github.com/ahmetb/kubectx): fast context and namespace switching
- [stern](https://github.com/stern/stern): tail logs across many Pods
- [netshoot](https://github.com/nicolaka/netshoot): network debugging container
- [Krew](https://krew.sigs.k8s.io/): the kubectl plugin manager

### Platform components

- Networking: [Cilium](https://docs.cilium.io/), [Calico](https://docs.tigera.io/calico/latest/about/), [Envoy Gateway](https://gateway.envoyproxy.io/docs/)
- Packaging and delivery: [Helm](https://helm.sh/docs/), [Kustomize](https://kubectl.docs.kubernetes.io/references/kustomize/), [Argo CD](https://argo-cd.readthedocs.io/), [Flux](https://fluxcd.io/flux/)
- Observability: [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack), [Grafana Loki](https://grafana.com/docs/loki/latest/), [OpenTelemetry](https://opentelemetry.io/docs/kubernetes/)
- Scaling: [metrics-server](https://github.com/kubernetes-sigs/metrics-server), [KEDA](https://keda.sh/), [Karpenter](https://karpenter.sh/)
- Security and policy: [Kyverno](https://kyverno.io/), [OPA Gatekeeper](https://open-policy-agent.github.io/gatekeeper/), [Trivy](https://trivy.dev/), [Kubescape](https://kubescape.io/), [External Secrets Operator](https://external-secrets.io/), [cert-manager](https://cert-manager.io/)
- Upgrades: [Pluto](https://github.com/FairwindsOps/pluto) and [kubent](https://github.com/doitintl/kube-no-trouble) for finding deprecated APIs

### Courses, books, and practice

- [Kubernetes Basics interactive tutorial](https://kubernetes.io/docs/tutorials/kubernetes-basics/)
- [Kubernetes the Hard Way](https://github.com/kelseyhightower/kubernetes-the-hard-way)
- [Kubernetes Up & Running, 3rd ed.](https://www.oreilly.com/library/view/kubernetes-up-and/9781098110192/) (Burns, Beda, Hightower, Evenson) for concepts, and [Kubernetes Patterns, 2nd ed.](https://www.oreilly.com/library/view/kubernetes-patterns-2nd/9781098131678/) (Ibryam, Huß) for design patterns
- [Linux Foundation LFS258 (Kubernetes Fundamentals)](https://training.linuxfoundation.org/training/kubernetes-fundamentals/) and [LFD259 (Kubernetes for Developers)](https://training.linuxfoundation.org/training/kubernetes-for-developers/), the official exam-prep courses
- [killer.sh](https://killer.sh/) exam simulators and free [Killercoda](https://killercoda.com/) browser-based scenarios
- [CNCF curriculum](https://github.com/cncf/curriculum) for the exact CKA, CKAD, and CKS domains

### Community help

- [Kubernetes Slack](https://slack.k8s.io/) (`#kubernetes-novice`, `#kubernetes-users`, `#kind`)
- [Kubernetes Discuss forum](https://discuss.kubernetes.io/)
- [Last Week in Kubernetes Development](https://lwkd.info/) for upcoming changes
- [CNCF Landscape](https://landscape.cncf.io/) to see where each ecosystem tool fits
