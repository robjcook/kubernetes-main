#!/usr/bin/env bash
# Delete the kubelab cluster and its kubeconfig entries.
set -euo pipefail
kind delete cluster --name kubelab
