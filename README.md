# Bernstein — Kubernetes deployment of a multi-service voting app

A school project (Epitech, DevOps module, autumn 2025) in which a small voting application is deployed on **Kubernetes** using only hand-written manifests: no Helm, no operators. The application code is provided as public Docker images; the work is the cluster configuration around it.

**Team of 2** — built together with [Santiago Pidcova Jimenez (@SantiagoPidji)](https://github.com/SantiagoPidji). See [Team and my contribution](#team-and-my-contribution).

## Assignment (summary)

The subject asks for the deployment of a five-part voting application (Flask `poll`, Redis, a Java `worker`, PostgreSQL, a Node `result` page) on a multi-node Kubernetes cluster, through one hand-written manifest per resource (19 file names are listed), with Traefik as reverse proxy and load balancer and cAdvisor for monitoring. It fixes, for each component, the image, the namespace, the replica count, the memory limit, the restart policy and the exposed ports (Traefik on NodePorts 30021 and 30042, `poll.dop.io` and `result.dop.io` routed through Ingress rules). Replicas of a service must run on different nodes, `POSTGRES_USER` and `POSTGRES_PASSWORD` must be in a Secret and every other variable in a ConfigMap, and namespaces and restart policies must always be written out. The evaluation is automatic, on the manifests.

How the repository compares (I read each manifest against these points):

- Images, namespaces (`default`, `kube-public` for Traefik, `kube-system` for cAdvisor), replica counts (2 for `poll`, `result` and Traefik, 1 elsewhere), memory limits (128M, 256M for the worker), restart policies, ports, NodePorts, hostnames and the Postgres volume path all match the subject; replicated workloads use pod anti-affinity.
- The Secret holds only `POSTGRES_USER` and `POSTGRES_PASSWORD`, the rest is in ConfigMaps, and the workloads read both through `envFrom`.
- The one real gap is the cAdvisor DaemonSet, which refers to a ServiceAccount that no manifest creates (see the limitations below).
- The subject itself names `cadvisor:latest`, so the unpinned tag is what was asked for.

## What the application does

Users vote on a web page; the vote goes through a queue and a worker into a database, and a second page shows the results.

```
 browser ──► Traefik (Ingress, NodePort) ──┬─► poll   (Flask, 2 replicas) ──► redis (queue)
                                           │                                    │
                                           └─► result (Node, 2 replicas) ◄── postgres ◄── worker (Java, 1 replica)
```

| Component | Image | Replicas | Role |
|---|---|---|---|
| poll | `epitechcontent/t-dop-600-poll:k8s` | 2 | Voting page, pushes votes to Redis |
| redis | `redis:5.0` | 1 | Vote queue |
| worker | `epitechcontent/t-dop-600-worker:k8s` | 1 | Moves votes from Redis to Postgres |
| postgres | `postgres:12` | 1 | Stores the votes |
| result | `epitechcontent/t-dop-600-result:k8s` | 2 | Results page |
| traefik | `traefik:3.1` | 2 | Ingress controller, dashboard on its own NodePort |
| cadvisor | `gcr.io/cadvisor/cadvisor` | 1 per node | Container metrics (DaemonSet) |

## What this repository contains

One manifest per resource (19 files at the root), written to be applied in a precise order:

- **Configuration**: credentials (`POSTGRES_USER`, `POSTGRES_PASSWORD`) live in a `Secret`; everything else (hosts, ports, database name) lives in `ConfigMap`s.
- **Scheduling**: every replicated workload uses a `requiredDuringScheduling` **pod anti-affinity** on `kubernetes.io/hostname`, so replicas land on different nodes.
- **Resilience and limits**: explicit namespaces, `restartPolicy: Always`, memory limits on every workload.
- **Networking**: `Service`s for each component, `Ingress` rules for `poll.dop.io` and `result.dop.io`, a Traefik `IngressClass`, and Traefik's own RBAC (`ServiceAccount`, `ClusterRole`, binding).
- **Monitoring**: cAdvisor as a `DaemonSet` on every node.

### Bonus (`bonus/`)

Not required by the subject: a full monitoring stack (**Prometheus + Grafana**) with a pre-provisioned Grafana data source, plus helper scripts (`deploy-subject.sh`, `deploy-subject-bonus.sh`, `deploy-with-monitoring.sh`, `cleanup.sh`) that apply everything in the right order, create the `votes` table, and tear it down. Scripts and some comments are written in French.

## Demo

The cluster itself cannot be screenshotted meaningfully, but the application it serves can. These captures show the five containers (poll, redis, worker, postgres, result) running together, **started locally with Docker, not on Kubernetes**: my manifests were not run live for these images. They illustrate what the manifests are meant to deploy.

| Voting page | Results page, live |
|---|---|
| ![Voting page](docs/screenshots/poll.png) | ![Results page](docs/screenshots/results.png) |

The application UI belongs to the course provider, not to us. It also has quirks that are not related to the manifests: the results page can briefly show a **negative percentage** (for example SaltStack at -1.0% while votes were coming in) or percentages that add up to 101%. From the numbers, the last option appears to be computed as 100 minus the sum of the other three rounded values. The bars also do not scale with the percentages. I did not modify the provided images.

## Running it

You need a Kubernetes cluster with at least **3 nodes** (otherwise the anti-affinity rules leave pods `Pending`) and `kubectl` configured.

```bash
# from the repository root
bash bonus/deploy-subject.sh
```

The script applies the manifests in dependency order (cAdvisor, Postgres, Redis, apps, Traefik), waits for the rollouts, then creates the `votes` table.

Then point the two hostnames at a node IP (`/etc/hosts` on Linux/macOS):

```
<NODE_IP>  poll.dop.io result.dop.io
```

| URL | What |
|---|---|
| `http://poll.dop.io:30021` | Voting page |
| `http://result.dop.io:30021` | Results page |
| `http://<NODE_IP>:30042` | Traefik dashboard |

### Try it on your laptop with kind

```bash
kind create cluster --name bernstein --config kind-config.yaml
bash bonus/deploy-subject.sh
echo "127.0.0.1 poll.dop.io result.dop.io" | sudo tee -a /etc/hosts
```

Then open `http://poll.dop.io:30021` and `http://result.dop.io:30021`. The `kind-config.yaml` file creates one control plane and two workers and publishes Traefik's NodePorts on localhost. This path was run on a Windows laptop (Docker Desktop, kind with `--image kindest/node:v1.34.0`; the newest default node image refuses cgroup v1 hosts). On kind the script's `NODE_IP` step finds nothing, so add the `/etc/hosts` line yourself (administrator rights needed on Windows). Port `30042` serves the Traefik dashboard, not the results page: the results page is on `30021` with the `result.dop.io` host.

With monitoring: `bash bonus/deploy-with-monitoring.sh` (see the known limitations: Grafana does not start with the manifests as submitted).

> The Secret in this repository contains a **placeholder** password (`demo-password`), not the one used in the original cluster. It was replaced in the whole git history. Change it before any real use.

## Team and my contribution

The git history (about 70 commits, one branch and one pull request per manifest) shows an even split: 22 commits each.

| Who | Mainly worked on |
|---|---|
| **Santiago** ([@SantiagoPidji](https://github.com/SantiagoPidji)) | Redis, `result` and `worker` deployments, Traefik (RBAC, deployment, service), Ingress fixes and `ingressClassName`, anti-affinity rules |
| **Carlos** ([@CarlosSB2028](https://github.com/CarlosSB2028)) | Postgres (Secret, ConfigMap, PVC, Deployment, Service), `poll` (Deployment, Service, Ingress), cAdvisor DaemonSet, Traefik NodePort and `IngressClass` fixes, the Prometheus/Grafana bonus and deployment scripts |

Reviews and merges alternated between the two of us through pull requests.

## What I learned

- Writing Kubernetes manifests that must work **without being able to iterate on a live cluster**: a lot of the history is small fixes (indentation, namespaces, memory units `Mi` vs `M`, Ingress class annotation vs field).
- How an Ingress controller really fits together: `IngressClass`, RBAC, Service type, NodePort.
- Pod anti-affinity and why the cluster size matters.
- Keeping a secret out of a repository, and cleaning it from history afterwards.

## Timeline

The project ran for three weeks (15 September to 5 October 2025), and our organisation was irregular. Apart from one commit on 16 September, nothing was committed for the first nine days. Work then came in bursts from 24 September to 5 October, with several days without any commit and the last pull requests merged on the final day. That left little time to test the manifests on a real cluster, which is why the issues listed below (the cAdvisor ServiceAccount, the Grafana Secret namespace) only surfaced when I ran everything on kind afterwards. Steadier work from the first week would have caught them.

## Known limitations

- The subject required the whole setup to be checked automatically on the manifests. My cAdvisor DaemonSet only scored partially in the grading (1/2 on that item). Re-running it on a kind cluster after the project showed the cause: the DaemonSet references a `cadvisor` ServiceAccount that no manifest creates, so no pod is scheduled (DESIRED 2, CURRENT 0). Adding that ServiceAccount makes it reach 2/2, but I left the manifests exactly as submitted.
- Traefik runs with `--api.insecure=true` so the dashboard is reachable on a NodePort. Acceptable for a school lab, not for production.
- `cadvisor:latest` is not pinned (the subject asks for that tag, so this is a limit of the lab rather than a deviation).
- Single replica for Postgres with a PVC and no backup.
- Tested after the project on a 3-node kind cluster (manifests unchanged from the submission): 22 pods Running (postgres, redis, worker, and 2 replicas each of poll, result and Traefik, spread over the two workers), `bonus/deploy-subject.sh` exits 0, and the poll and result pages answer HTTP 200 through Traefik. The cAdvisor DaemonSet stays at 0/2 for the reason above. The screenshots above come from the same application run with Docker, not from that cluster.
- Monitoring bonus: Prometheus starts and answers (it only scrapes cAdvisor when the DaemonSet runs), but Grafana does not start because `grafana-admin` Secret has no namespace, so it is created in `default` while the Grafana pod is in `monitoring` (`secret "grafana-admin" not found`). Adding `namespace: monitoring` would fix it; not applied.

## Academic integrity

This repository is published as a portfolio piece. The subject and the provided material are **not** included, only the manifests written by the two of us. If you are an Epitech student, do not copy this work: your own understanding is the point of the exercise.
