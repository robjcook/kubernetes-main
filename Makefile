KUBECTL := kubectl --context kind-kubelab

.PHONY: up down diff status experiments

up:           ## create the kind cluster and apply manifests/ (idempotent)
	./scripts/up.sh

down:         ## delete the cluster
	./scripts/down.sh

diff:         ## show what applying manifests/ would change (exit code 1 = differences)
	$(KUBECTL) diff --server-side -f manifests/

status:
	$(KUBECTL) get nodes -o wide
	$(KUBECTL) get deploy,rs,pods -o wide

experiments:  ## re-run the Phase 1 experiments and save the output
	./phase1/experiments.sh 2>&1 | tee phase1/experiments.out
