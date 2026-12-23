# kubernetes-main

My working repository for learning Kubernetes one phase at a time, following [the learning plan](kubernetes-learning-plan.md). The project, `kubelab`, is a small application platform built around [podinfo](https://github.com/stefanprodan/podinfo). It runs on a local [kind](https://kind.sigs.k8s.io/) cluster first, then on a cluster built with `kubeadm`.

## Phases

| Phase | Topic | Status |
| --- | --- | --- |
| 1 | The API, `kubectl`, and a first cluster | in progress ([notes](NOTES.md), [experiments](phase1/experiments.sh), [output](phase1/experiments.out)) |
| 2 | Workloads: Deployments, probes, sidecars, Jobs | |
| 3 | Configuration, Secrets, and storage | |
| 4 | Services, DNS, Gateway API, NetworkPolicy | |
| 5 | RBAC, Pod Security, admission policy | |
| 6 | Scheduling, scaling, observability, troubleshooting | |
| 7 | kubeadm, upgrades, etcd backup, GitOps | |

## Setup

Requires a running Docker (Docker Desktop, OrbStack, or Colima) and:

```bash
brew install kind kubectl jq yq k9s
```

```bash
make up
```

`make up` creates the cluster (one control plane, two workers) and applies `manifests/`. It is safe to re-run. Creating the cluster also makes `kind-kubelab` your current `kubectl` context; the scripts always name that context explicitly, so they never touch another cluster.

| Command | What it does |
| --- | --- |
| `make status` | Show nodes, Deployment, ReplicaSet, and Pods |
| `make diff` | Show what applying `manifests/` would change |
| `make experiments` | Re-run the Phase 1 experiments and save the output |
| `make down` | Delete the cluster |

## Versions

| Component | Version |
| --- | --- |
| Kubernetes (kind node image, pinned by digest) | v1.37.0 |
| kind | v0.33.0 |
| kubectl | v1.38.0 (within the supported one-minor skew) |
| podinfo | 6.16.0 |

## Layout

```
kubernetes-learning-plan.md   the plan this repository follows
kind/cluster.yaml             cluster definition
manifests/                    desired state, applied with server-side apply
scripts/up.sh, down.sh        create and delete the cluster
phase1/experiments.sh, .out   control-loop and field-ownership experiments, with captured output
NOTES.md                      notes and exercises, by phase
```
