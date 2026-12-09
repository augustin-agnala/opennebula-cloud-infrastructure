# deploy/ : ce que l'équipe a ajouté ou modifié autour de one-deploy

Le code de one-deploy n'est pas republié ici. Il vient de l'amont :

- dépôt : <https://github.com/OpenNebula/one-deploy>
- commit utilisé : `abc01b0` du 16/10/2025 (« Prevent unneeded pci_passthrough code execution »), soit `release-1.3.0` plus 15 commits, avant `release-1.4.0` ;
- version d'OpenNebula déployée : 7.0 (dépôt `community`).

La copie de one-deploy importée dans le GitLab du projet le 14/11/2025 a été comparée fichier par fichier avec ce commit (hors sous-module `vendor/ceph-ansible`, non utilisé). Seuls les fichiers listés ci-dessous diffèrent.

## Contenu

```
deploy/
├── inventory/
│   ├── aio/              # all-in-one : frontend + KVM sur une machine
│   ├── cluster/          # 1 frontend + 2 nœuds KVM, datastores en ssh
│   └── ha-cluster-nfs/   # 3 frontends Raft + KVM, VIP, NFS partagé
└── patches/
    ├── 0001-ansible-cfg.diff
    ├── 0002-requirements-yml.diff
    └── 0003-auth-files-flow-gate-gui.diff
```

Les inventaires sont nettoyés : adresses remplacées par un plan fictif en `10.10.0.0/24`, mot de passe `oneadmin` remplacé par `vault_one_pass` (fourni par AWX ou `ansible-vault`).

## Reproduire

```bash
git clone https://github.com/OpenNebula/one-deploy.git
cd one-deploy && git checkout abc01b0
for p in ../deploy/patches/*.diff; do patch -p1 < "$p"; done
ansible-galaxy collection install -r requirements.yml
cd ..

# préalable sur chaque hôte : bridge OVS puis chaîne complète
ansible-playbook -i deploy/inventory/ha-cluster-nfs/hosts.yml playbooks/ovs-bridge.yml
ansible-playbook -i deploy/inventory/ha-cluster-nfs/hosts.yml playbooks/deploy.yml --ask-vault-pass
```

`playbooks/deploy.yml` importe `../one-deploy/playbooks/main.yml` : le clone amont doit se trouver à la racine de ce dépôt (il est ignoré par `.gitignore`).

## Détail des patches

**0001 : `ansible.cfg`.** L'inventaire par défaut pointe vers l'inventaire de l'équipe au lieu de `inventory/example.yml`, et l'option `-q` (mode silencieux de SSH) est retirée de `ssh_args`, ce qui laisse apparaître les messages SSH dans les logs.

**0002 : `requirements.yml`.** La collection `openstack/ansible-config_template`, installée en Git depuis `opendev.org`, est commentée. Elle sert à la partie Ceph (ceph-ansible), que le projet n'utilisait pas ; la retirer supprime une dépendance Git externe à chaque installation des collections. Le dépôt ne garde pas trace d'une autre raison.

**0003 : rôles `flow`, `gate` et `gui`.** Ajouté le 18/12/2025 pendant la mise au point du cluster HA. Avant de configurer OneFlow, OneGate et FireEdge, le patch crée leurs fichiers d'authentification (`oneflow_auth`, `onegate_auth`, `sunstone_auth`) en copiant `/var/lib/one/.one/one_auth`, et attend jusqu'à 30 s que `one_auth` existe (commentaire du patch : « pour les déploiements HA »). `force: false` garde un fichier déjà présent, donc une relance ne change rien.

## Écarts relevés dans les inventaires d'origine

Le nettoyage a aussi corrigé des variables qui n'avaient pas d'effet :

| Variable d'origine | Constat | Version publiée |
|---|---|---|
| `fstab[].dst` | one-deploy lit `path` (défaut `/var/lib/one/datastores`). Le montage marchait grâce à la valeur par défaut. | `path` |
| option NFS `intr` | ignorée par les noyaux récents | retirée |
| `one_db_backend`, `one_db`, `raft_leader_hook`, `br_ovs_ip`, `nfs_exports` | non lues par one-deploy (la base et le hook Raft sont gérés par les rôles amont, les exports par `preinstall.yml`) | retirées |
| `-vvv` dans `ansible_ssh_common_args` | verbosité de débogage laissée dans l'inventaire | retirée |
| `HostKeyAlgorithms=+ssh-rsa`, `StrictHostKeyChecking=no` | contournements de lab | retirés |
