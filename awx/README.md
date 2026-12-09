# AWX : exécution centralisée des déploiements

AWX tourne sur une VM Debian 12 dédiée, dans un K3s mono-nœud, installé avec l'AWX Operator. Il exécute les playbooks du dépôt GitLab de l'équipe sur les hôtes OpenNebula.

## Contenu

| Fichier | Rôle |
|---|---|
| `prepare-managed-host.sh` | Prépare un hôte cible : utilisateur `ansible`, sudo sans mot de passe, clé publique d'AWX, SSH par clé seule. |
| `k8s/coredns-forward.yml` | Correctif DNS de CoreDNS pour que le pod `awx-task` résolve le GitLab. |
| `k8s/awx-storage.yml` | Volumes persistants (PostgreSQL, projets) en `hostPath`. |
| `k8s/awx-instance.yml` | Ressource `AWX` de l'opérateur, avec timeouts et traces Git augmentés. |

## Installation (résumé de la procédure du projet)

```bash
# 1. K3s
curl -sfL https://get.k3s.io | sh -
mkdir -p ~/.kube && sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config && sudo chown "$USER" ~/.kube/config

# 2. Correctif DNS puis redémarrage de CoreDNS
kubectl apply -f k8s/coredns-forward.yml
kubectl -n kube-system rollout restart deployment/coredns

# 3. AWX Operator (dernière release taguée)
git clone https://github.com/ansible/awx-operator.git && cd awx-operator
git checkout "$(git describe --tags --abbrev=0)"
kubectl create ns awx && kubectl config set-context --current --namespace=awx
make deploy && cd ..

# 4. Stockage et instance AWX
sudo mkdir -p /data/postgres-13 /data/projects
kubectl apply -f k8s/awx-storage.yml -f k8s/awx-instance.yml
kubectl -n awx wait --for=condition=ready pod -l app.kubernetes.io/name=awx --timeout=600s

# 5. Mot de passe admin initial
kubectl -n awx get secret awx-admin-password -o go-template='{{.data.password | base64decode}}'
```

## Configuration dans l'interface

1. **Credential « Source Control »** : jeton d'accès GitLab en lecture sur le dépôt.
2. **Credential « Machine »** : utilisateur `ansible`, clé privée générée pour AWX, escalade `sudo`.
3. **Projet** : dépôt GitLab, branche `dev`, options « Clean », « Delete on update » et « Update revision on launch » cochées (sinon AWX gardait des copies périmées).
4. **Inventaire** : source « Sourced from a project », fichier `deploy/inventory/<scenario>/hosts.yml`.
5. **Job template** : playbook `playbooks/deploy.yml`, variable chiffrée `vault_one_pass` en extra var ou credential Vault.

Chaque hôte cible reçoit d'abord la clé publique d'AWX :

```bash
sudo ./prepare-managed-host.sh "ssh-ed25519 <cle-publique-awx> awx@ansible"
```
