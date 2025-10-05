#!/usr/bin/env bash
set -euo pipefail
say(){ printf "\n==> %s\n" "$*"; }

say "1) Déploiement dans l'ordre EXACT du sujet"

# cAdvisor (DaemonSet, namespace kube-system)
kubectl apply -f bonus/cadvisor/cadvisor.daemonset.yaml
kubectl apply -f bonus/cadvisor/cadvisor.service.yaml

# Postgres: Secret -> ConfigMap -> PVC -> Deployment -> Service
kubectl apply -f bonus/postgres/postgres.secret.yaml \
              -f bonus/postgres/postgres.configmap.yaml \
              -f bonus/postgres/postgres.volume.yaml \
              -f bonus/postgres/postgres.deployment.yaml \
              -f bonus/postgres/postgres.service.yaml

# Redis: ConfigMap -> Deployment -> Service
kubectl apply -f bonus/redis/redis.configmap.yaml \
              -f bonus/redis/redis.deployment.yaml \
              -f bonus/redis/redis.service.yaml

# Apps: Deployments -> Services -> Ingresses
kubectl apply -f bonus/poll/poll.deployment.yaml \
              -f bonus/worker/worker.deployment.yaml \
              -f bonus/result/result.deployment.yaml \
              -f bonus/poll/poll.service.yaml \
              -f bonus/result/result.service.yaml \
              -f bonus/poll/poll.ingress.yaml \
              -f bonus/result/result.ingress.yaml

# Traefik: RBAC -> Deployment -> Service
kubectl apply -f bonus/traefik/traefik.rbac.yaml \
              -f bonus/traefik/traefik.deployment.yaml \
              -f bonus/traefik/traefik.service.yaml

say "2) Attente des Deployments Ready"
kubectl -n kube-public rollout status deploy/traefik-deployment
kubectl -n default     rollout status deploy/postgres-deployment
kubectl -n default     rollout status deploy/redis-deployment
kubectl -n default     rollout status deploy/poll-deployment
kubectl -n default     rollout status deploy/result-deployment
kubectl -n default     rollout status deploy/worker-deployment

say "3) Création de la table 'votes' dans Postgres (comme dans le sujet)"
PGUSER=$(kubectl -n default get secret postgres-secret -o jsonpath='{.data.POSTGRES_USER}' | base64 -d)
PGDB=$(kubectl -n default get configmap postgres-config -o jsonpath='{.data.POSTGRES_DB}')
PGPOD=$(kubectl -n default get pods -l app=postgres -o jsonpath='{.items[0].metadata.name}')
echo "CREATE TABLE IF NOT EXISTS votes (id text PRIMARY KEY, vote text NOT NULL);" \
| kubectl exec -i -n default "$PGPOD" -- sh -lc "psql -U \"$PGUSER\" -d \"$PGDB\""

say "4) Ajouter poll.dop.io & result.dop.io dans /etc/hosts (NodePort 30021)"
NODE_IP=$(kubectl get nodes -o jsonpath='{range .items[*]}{range .status.addresses[?(@.type=="ExternalIP")]}{.address}{" "}{end}{end}' | awk '{print $1}')
if [ -n "${NODE_IP:-}" ] && command -v sudo >/dev/null 2>&1; then
  sudo sed -i '/poll\.dop\.io/d;/result\.dop\.io/d' /etc/hosts || true
  echo "$NODE_IP poll.dop.io result.dop.io" | sudo tee -a /etc/hosts >/dev/null
  say "Ajouté: $NODE_IP poll.dop.io result.dop.io"
else
  say "Pas d'ExternalIP ou pas de sudo: ajoute manuellement dans /etc/hosts"
fi

say "5) Sanity checks"
kubectl get ingress -n default -o wide
kubectl get svc traefik -n kube-public -o wide
kubectl get endpoints -n default | grep -E 'poll|result' || true

say "6) Tests HTTP via NodePort (30021)"
if [ -n "${NODE_IP:-}" ]; then
  echo "curl -I -H 'Host: poll.dop.io'   http://$NODE_IP:30021"
  curl -sSI -H "Host: poll.dop.io"   "http://$NODE_IP:30021" | sed -n '1,12p' || true
  echo
  echo "curl -I -H 'Host: result.dop.io' http://$NODE_IP:30021"
  curl -sSI -H "Host: result.dop.io" "http://$NODE_IP:30021" | sed -n '1,12p' || true
fi

say "OK. Ouvre: http://poll.dop.io:30021  et  http://result.dop.io:30021"
echo "Dashboard Traefik: via port-forward -> kubectl -n kube-public port-forward svc/traefik 30042:8080"
