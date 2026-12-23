# Notes

## Phase 1 — The API, kubectl, and your first cluster

### Exercises

Run `make up` first.

- [ ] `kubectl config get-contexts`: which cluster is current, and what namespace does it default to?
- [ ] `kubectl api-resources | less`: which kinds are namespaced and which are not?
- [ ] `kubectl explain deployment.spec.strategy --recursive`: find the default for `maxUnavailable` without leaving the terminal.
- [ ] `kubectl get --raw /apis | jq '.groups[].name'`, then `kubectl get pods -v=8`: which URL does `kubectl` actually call?
- [ ] In one terminal run `kubectl get pods -w`; in another, `kubectl delete pod -l app=web`. Which appears first, the replacement or the end of the old Pod?
- [ ] Regenerate `manifests/web-deployment.yaml` with the command in its header and compare it to the trimmed version.
- [ ] Change `replicas` in the manifest, run `make diff`, then `make up`.
- [ ] `kubectl get deploy web -o kyaml`: how does KYAML differ from the usual YAML output?
- [ ] Open `k9s` and find the same Deployment, ReplicaSet, and Pods.
- [ ] `make down && make up`: is the result the same?

### Concepts in my own words

Fill these in as you work; the deliverable is your understanding, not the plan's.

**The control loop.** What happens between `kubectl apply` and a running container, and which component does each step:

**What `managedFields` showed me.** Who owned `spec.replicas` before and after `kubectl scale`, and why the next apply was refused:

**What happened when I deleted a Pod.** What came back, what was different about it, and which controller did the work:

### What the experiments showed

From [`phase1/experiments.sh`](phase1/experiments.sh), run on 2026-12-22 against Kubernetes v1.37.0. Full output is in [`phase1/experiments.out`](phase1/experiments.out).

- **The control plane is itself Pods.** etcd, the API server, the scheduler, and the controller manager all run in `kube-system` on `kubelab-control-plane`, using the node's own IP rather than a Pod IP.
- **A replacement Pod is a new Pod.** After deleting both `web` Pods, two came back with new names, UIDs, and IPs, and one landed on a different node. Nothing was restarted.
- **Labels decide membership, not names.** Relabeling one Pod from `app=web` to `app=quarantined` made the ReplicaSet drop its `ownerReferences` and create a replacement. The relabeled Pod kept running with no owner, which is a handy way to take a misbehaving Pod out of service and still inspect it.
- **`kubectl scale` takes ownership of `spec.replicas`.** Before it, the `Apply` manager owned the field. Afterwards a separate `kubectl` entry (operation `Update`, subresource `scale`) did.
- **So the next `apply --server-side` was refused** with a conflict on `.spec.replicas`, instead of silently undoing the change. `--force-conflicts` took the field back and returned the Deployment to two replicas. `kubectl diff --server-side` fails with the same conflict, so it reports the disagreement but doesn't show the diff.
- **Deleting the owner deletes everything below it.** Removing the Deployment garbage-collected its ReplicaSet and Pods, and applying the file recreated it all.

### For Phase 2

- `spec.selector` is immutable. The manifest here selects on `app: web`, and Phase 2 switches to `app.kubernetes.io/name: web`, so the Deployment has to be deleted and recreated once.
- `kubectl get -o yaml` hides `managedFields`; add `--show-managed-fields`.
