#!/usr/bin/env bash
set -euo pipefail
say(){ printf "\n==> %s\n" "$*"; }

say "Nettoyage: ressources du sujet (apps, DB, Traefik, cAdvisor)"
# Applications + Ingresses + Services (delete Deployments AVANT PVC)
kubectl delete deploy   poll-deployment   -n default --ignore-not-found
kubectl delete deploy   result-deployment -n default --ignore-not-found
kubectl delete deploy   worker-deployment -n default --ignore-not-found
kubectl delete deploy   redis-deployment  -n default --ignore-not-found
kubectl delete deploy   postgres-deployment -n default --ignore-not-found

kubectl delete svc      poll-service   -n default --ignore-not-found
kubectl delete svc      result-service -n default --ignore-not-found
kubectl delete svc      redis-service  -n default --ignore-not-found
kubectl delete svc      postgres-service -n default --ignore-not-found
kubectl delete ingress  poll-ingress   -n default --ignore-not-found
kubectl delete ingress  result-ingress -n default --ignore-not-found

kubectl delete configmap postgres-config -n default --ignore-not-found
kubectl delete configmap redis-config    -n default --ignore-not-found
kubectl delete secret    postgres-secret -n default --ignore-not-found
kubectl delete pvc       postgres-pvc    -n default --ignore-not-found

# Traefik (kube-public)
kubectl delete deploy traefik-deployment -n kube-public --ignore-not-found
kubectl delete svc    traefik            -n kube-public --ignore-not-found
kubectl delete serviceaccount traefik    -n kube-public --ignore-not-found
kubectl delete clusterrolebinding traefik-cluster-role-binding --ignore-not-found
kubectl delete clusterrole       traefik-cluster-role         --ignore-not-found
kubectl delete ingressclass traefik --ignore-not-found=true 2>/dev/null || true

# cAdvisor
kubectl delete daemonset cadvisor -n kube-system --ignore-not-found

say "Nettoyage: BONUS monitoring (Prometheus/Grafana)"
kubectl delete ns monitoring --ignore-not-found

say "OK - cluster nettoyé."
