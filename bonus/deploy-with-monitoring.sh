#!/usr/bin/env bash
set -euo pipefail
say(){ printf "\n==> %s\n" "$*"; }

# --------------------------------------------------------------------
# 0) Déployer le sujet (pré-requis: Traefik NodePort + cAdvisor DS)
# --------------------------------------------------------------------
if [ -x ./bonus/deploy-subject-bonus.sh ]; then
  say "Déploiement du sujet (pré-requis)"
  ./bonus/deploy-subject-bonus.sh
else
  say "AVERTISSEMENT: ./bonus/deploy-subject-bonus.sh introuvable. Je continue (en supposant que le sujet est déjà déployé)."
fi

# Vérif Traefik
kubectl -n kube-public get svc traefik >/dev/null 2>&1 || {
  echo "ERREUR: Service Traefik introuvable (ns kube-public). Déploie d'abord le sujet."
  exit 1
}

# --------------------------------------------------------------------
# 1) Namespace monitoring + Service cAdvisor (kube-system)
# --------------------------------------------------------------------
say "1) Namespace monitoring + Service cAdvisor (kube-system)"
kubectl apply -f bonus/monitoring/monitoring.namespace.yaml

# Service cAdvisor (au cas où)
kubectl apply -f bonus/cadvisor/cadvisor.service.yaml

# --------------------------------------------------------------------
# 2) Appliquer la stack Monitoring
#    (on applique d’abord les CM/Secrets séparés si présents,
#     puis le bundle pour RBAC / Deploy / Svc / Ingress)
# --------------------------------------------------------------------
say "2) Appliquer ConfigMaps & Secret"
[ -f bonus/monitoring/monitoring.prometheus-configmap.yaml ] && kubectl apply -f bonus/monitoring/monitoring.prometheus-configmap.yaml
[ -f bonus/monitoring/monitoring.grafana-secret.yaml ]       && kubectl apply -f bonus/monitoring/monitoring.grafana-secret.yaml
[ -f bonus/monitoring/monitoring.grafana-datasources.configmap.yaml ] && kubectl apply -f bonus/monitoring/monitoring.grafana-datasources.configmap.yaml

say "2b) Appliquer le bundle (RBAC, Deploy, Services, Ingress)"
kubectl apply -f bonus/monitoring/monitoring-bundle.yaml

# --------------------------------------------------------------------
# 3) Attendre Prometheus & Grafana Ready
# --------------------------------------------------------------------
say "3) Attendre Prometheus & Grafana Ready"
kubectl -n monitoring rollout status deploy/prometheus-deployment
kubectl -n monitoring rollout status deploy/grafana-deployment

# --------------------------------------------------------------------
# 4) /etc/hosts -> prometheus.dop.io & grafana.dop.io pointant vers NodeIP
# --------------------------------------------------------------------
say "4) Ajouter prometheus.dop.io & grafana.dop.io dans /etc/hosts"
NODE_IP=$(kubectl get nodes -o jsonpath='{range .items[*]}{range .status.addresses[?(@.type=="ExternalIP")]}{.address}{" "}{end}{end}' | awk '{print $1}')
if [ -n "${NODE_IP:-}" ] && command -v sudo >/dev/null 2>&1; then
  sudo sed -i '/prometheus\.dop\.io/d;/grafana\.dop\.io/d' /etc/hosts || true
  echo "$NODE_IP prometheus.dop.io grafana.dop.io" | sudo tee -a /etc/hosts >/dev/null
  say "Ajouté: $NODE_IP prometheus.dop.io grafana.dop.io"
else
  say "Pas d'ExternalIP ou pas de sudo: ajoute manuellement dans /etc/hosts:"
  echo "  <NODE_PUBLIC_IP> prometheus.dop.io grafana.dop.io"
fi

# --------------------------------------------------------------------
# 5) Sanity checks
# --------------------------------------------------------------------
say "5) Sanity checks monitoring"
kubectl -n monitoring get deploy,svc,ingress
echo

if [ -n "${NODE_IP:-}" ]; then
  echo "Prometheus -> curl -I -H 'Host: prometheus.dop.io' http://$NODE_IP:30021/graph"
  curl -sSI -H "Host: prometheus.dop.io" "http://$NODE_IP:30021/graph" | sed -n '1,10p' || true
  echo
  echo "Grafana    -> curl -I -H 'Host: grafana.dop.io'    http://$NODE_IP:30021/login"
  curl -sSI -H "Host: grafana.dop.io"    "http://$NODE_IP:30021/login" | sed -n '1,10p' || true
fi

say "OK. Ouvre :"
echo " - Prometheus: http://prometheus.dop.io:30021"
echo " - Grafana:    http://grafana.dop.io:30021"
