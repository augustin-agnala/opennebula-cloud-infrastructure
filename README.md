# Cloud privé OpenNebula en haute disponibilité

Plateforme OpenNebula 7.0 à trois frontends Raft, déployée par Ansible et AWX, qui fournit à chaque groupe d'utilisateurs un environnement isolé (VM, réseau, stockage).

![Ansible](https://img.shields.io/badge/Ansible-AWX-1f2937) ![OpenNebula](https://img.shields.io/badge/OpenNebula-7.0-1f2937) ![KVM](https://img.shields.io/badge/KVM-libvirt-1f2937) ![Open vSwitch](https://img.shields.io/badge/Open%20vSwitch-VXLAN-1f2937)

![Architecture du POC](docs/diagrams/architecture-poc.svg)

> **English summary.** Private cloud on OpenNebula 7.0 (team of 5, Sept 2025 to Jan 2026): three Raft frontends that also run KVM, shared NFS datastores, Open vSwitch networking with a virtual router and an SSH bastion per tenant. Deployment runs from AWX: pre-install playbooks, the upstream `one-deploy` collection (pinned commit, three small patches), then post-install checks and automated tests published to Allure. I was project lead and de facto tech lead; I built the AWX integration on my own and co-wrote the pre/post-install playbooks and the Open vSwitch networking.

## Vue d'ensemble

Projet de fin d'études du cycle ingénieur ESEO (option Cloud, Systèmes et Sécurité), réalisé en équipe de 5 du 18/09/2025 au 20/01/2026, en Scrum (Taiga pour le backlog, GitLab pour le code). Le besoin : remplacer des machines partagées, inaccessibles hors du campus et mal isolées pour les travaux de sécurité, par un cloud privé où un enseignant crée un lab, l'attribue à des étudiants, et où chacun accède à ses VM par SSH ou par l'interface web. Périmètre : POC sur machines virtuelles, puis cible de pré-production et de production sur des serveurs de l'école.

![Poster du projet](docs/images/poster-opennebula.png)

*Poster du projet, décembre 2025 (bandeau des noms retiré).*

## Points clés

- **Haute disponibilité** : trois frontends OpenNebula en cluster Raft, chacun également hyperviseur KVM, VIP portée par le leader.
- **Stockage partagé** : datastores NFSv4 en mode `shared`, migration des VM sans copie des disques.
- **Isolation des tenants** : réseaux VXLAN sur Open vSwitch, routeur virtuel (passerelle et NAT) et bastion SSH par tenant.
- **Déploiement de bout en bout depuis AWX** : préparation du bridge OVS, pré-installation, collection officielle one-deploy, post-installation.
- **Amont figé** : one-deploy épinglé sur un commit, ajouts limités à trois inventaires, trois playbooks autour et trois petits patches.
- **Recette automatisée** : playbooks de tests, rapports JUnit XML publiés dans Allure par la CI GitLab.

## Architecture

**Calcul et contrôle.** Trois machines Debian portent chacune un frontend OpenNebula (oned, FireEdge) et un hyperviseur KVM. Les frontends forment un cluster Raft ; le leader porte une VIP sur le bridge `br-ovs`. Une variante all-in-one et une variante 1 frontend + 2 nœuds ont servi aux premières itérations.

**Stockage.** Un serveur NFS dédié exporte `/storage/one_datastores`, monté en NFSv4 sur `/var/lib/one/datastores` de chaque nœud (datastores en mode `shared`).

**Réseau.** L'interface physique de chaque hôte devient un port d'un switch Open vSwitch `br-ovs`, qui porte l'IP de management. Les réseaux des tenants sont des VXLAN au-dessus de `br-ovs` (VLAN ID attribué automatiquement, MTU 1450 pour l'en-tête VXLAN). Un routeur virtuel fait la passerelle et le NAT ; un bastion SSH a une interface dans chaque LAN pour le rebond. La bascule de l'interface dans `br-ovs` coupe la session SSH : le playbook passe par un redémarrage réseau détaché puis attend le retour de l'hôte.

![Réseau des tenants](docs/diagrams/reseau-tenants.svg)

**Chaîne de déploiement.** Tout part du dépôt GitLab et s'exécute depuis AWX : un job prépare le bridge OVS (une fois par hôte), puis `deploy.yml` enchaîne pré-installation, playbook principal de one-deploy et post-installation. Le playbook de tests HA produit des rapports JUnit XML que la CI GitLab publie dans Allure.

![Chaîne de déploiement](docs/diagrams/chaine-deploiement.svg)

### Adaptations de one-deploy

Décision : OpenNebula (open source, sans licence), déployé avec la collection officielle [one-deploy](https://github.com/OpenNebula/one-deploy) plutôt que par des scripts maison. Le code amont n'est pas republié : cloner <https://github.com/OpenNebula/one-deploy> au commit **`abc01b0`** (16/10/2025, `release-1.3.0` + 15 commits). La copie de l'équipe, comparée fichier par fichier avec ce commit, ne modifie que cinq fichiers amont en dehors des inventaires, playbooks et Terraform ajoutés à côté. Les modifications sont fournies en patches dans [`deploy/patches/`](deploy/patches/).

| Fichier amont | Modification | Raison |
|---|---|---|
| `ansible.cfg` | inventaire par défaut vers celui de l'équipe ; `-q` retiré de `ssh_args` | lancer sans `-i`, voir les messages SSH dans les logs |
| `requirements.yml` | collection `openstack/ansible-config_template` (Git, opendev.org) commentée | elle ne sert qu'à ceph-ansible, non utilisé |
| `roles/flow/tasks/config.yml` | création de `oneflow_auth` à partir de `one_auth`, attente de `one_auth` | démarrage de OneFlow en cluster HA |
| `roles/gate/tasks/config.yml` | même chose pour `onegate_auth` | démarrage de OneGate en cluster HA |
| `roles/gui/tasks/main.yml` | même chose pour `sunstone_auth` | démarrage de FireEdge en cluster HA |
| `inventory/` (ajouts) | trois scénarios : all-in-one, cluster, cluster HA + NFS | fichiers nettoyés dans [`deploy/inventory/`](deploy/inventory/) |
| `playbooks/` (ajouts) | `preinstall.yml`, `postinstall.yml`, `deploy.yml` qui importe `main.yml` | préparation et contrôle autour du playbook amont, sans toucher à ses rôles |

Détail des patches et des corrections apportées aux inventaires : [`deploy/README.md`](deploy/README.md).

## Stack

| Domaine | Outils |
|---|---|
| Virtualisation | OpenNebula 7.0 (édition community), KVM/libvirt, FireEdge (Sunstone) |
| Automatisation | Ansible, one-deploy, AWX sur K3s (AWX Operator), Terraform (provider OpenNebula) pour les tenants et le réseau |
| Réseau | Open vSwitch, VXLAN, appliance Virtual Router d'OpenNebula, bastion SSH |
| Stockage | NFSv4 (serveur dédié ; TrueNAS envisagé pour la cible) |
| Qualité | playbooks de tests Ansible, JUnit XML, Allure, CI GitLab |
| Outillage d'équipe | GitLab, Taiga (Scrum), Keycloak, Prometheus et Grafana auto-hébergés |

## Démarrage rapide

Prérequis : Ansible 2.15 ou plus, trois VM Debian 12 et une VM NFS joignables en SSH par l'utilisateur `ansible` (voir `awx/prepare-managed-host.sh`).

```bash
git clone https://github.com/OpenNebula/one-deploy.git
(cd one-deploy && git checkout abc01b0 && for p in ../deploy/patches/*.diff; do patch -p1 < "$p"; done)
ansible-galaxy collection install -r one-deploy/requirements.yml

INV=deploy/inventory/ha-cluster-nfs/hosts.yml
ansible-playbook -i $INV playbooks/ovs-bridge.yml
ansible-playbook -i $INV playbooks/deploy.yml --ask-vault-pass
ansible-playbook -i $INV playbooks/network/01-create-public-wans.yml
ansible-playbook -i $INV playbooks/network/02-create-vrouters.yml --ask-vault-pass
ansible-playbook -i $INV tests/tests-opennebula-ha-nfs.yml
```

Dans AWX, la même chaîne correspond à un projet pointant sur ce dépôt, un inventaire « sourced from project » et un job template sur `playbooks/deploy.yml` (procédure dans [`awx/README.md`](awx/README.md)).

## Structure du dépôt

```
.
├── awx/                      # installation d'AWX et préparation des hôtes cibles
│   ├── k8s/                  # CoreDNS, stockage, ressource AWX
│   └── prepare-managed-host.sh
├── deploy/                   # tout ce qui touche à one-deploy
│   ├── inventory/            # aio, cluster, ha-cluster-nfs (adressage fictif)
│   └── patches/              # 3 patches sur le commit amont abc01b0
├── playbooks/
│   ├── ovs-bridge.yml        # bridge br-ovs (reconstruit)
│   ├── preinstall.yml
│   ├── deploy.yml            # pré-installation, one-deploy, post-installation
│   ├── postinstall.yml
│   └── network/              # WAN et routeurs virtuels
├── tests/                    # recette HA, CI Allure, résultats archivés
└── docs/
    ├── diagrams/             # sources Graphviz et SVG
    └── images/               # poster
```

## Résultats

- Trois scénarios déployés avec la même chaîne : all-in-one, cluster 1 + 2, puis cluster HA à trois frontends avec NFS partagé.
- Recette automatisée du all-in-one : 5 tests sur 5 réussis lors des deux exécutions archivées (19/11/2025 et 28/11/2025), dans [`tests/allure-results/`](tests/allure-results/) : service OpenNebula, connexion `oneadmin`, 3 datastores, hôtes, réseaux virtuels.
- Cahier de tests du cluster HA : plus de 130 scénarios (prérequis, NFS, base, Raft, VIP, réseau, interface, bascule) et un playbook qui en automatise une partie, exécuté sur le cluster le 20/01/2026.

## État du projet

- **Repris du dépôt du projet et nettoyé** : `preinstall.yml`, `postinstall.yml`, `deploy.yml`, inventaires, patches, playbooks `network/`, playbook de tests, CI Allure, script de préparation des hôtes AWX, manifestes AWX (extraits du guide d'installation de l'équipe). Nettoyage : adresses et noms remplacés par un plan fictif, mots de passe passés en variables chiffrées, modules en FQCN, quelques bugs corrigés (index keepalived, variable de jeton qui se référençait elle-même, mot de passe `oneadmin` affiché dans les logs).
- **Reconstruit** : `playbooks/ovs-bridge.yml`. Pendant le projet, la bascule sur `br-ovs` se faisait à la main avec la procédure du README de l'équipe ; le playbook reprend exactement cette configuration (`/etc/network/interfaces`, `OVSBridge` / `OVSPort`) sous forme idempotente.
- **Non publié** : le code de one-deploy (lien amont ci-dessus) et le Terraform des tenants, écrit par un autre membre.
- Le dépôt public d'origine de l'équipe ne contenait que deux fichiers d'inventaire ajoutés au fork (05/11/2025) ; les patches viennent du GitLab du projet.
- Tous les playbooks passent `ansible-playbook --syntax-check`.
- Recette HA du 20/01/2026 : seul le fichier d'environnement du rapport a été archivé ; aucun taux de réussite ni chiffre de disponibilité n'est donc publié.

## Mon rôle

Chef de projet et, dans les faits, référent technique de l'équipe pour le choix des outils et la façon de faire.

- **Intégration AWX** (seul) : AWX sur K3s avec l'AWX Operator, liaison au GitLab par jeton, credentials, inventaires tirés du dépôt, job template qui enchaîne toute la chaîne. Résolution des échecs de synchronisation du projet : le pod `awx-task` ne résolvait pas le nom du GitLab depuis le réseau de l'école (correctif CoreDNS, timeouts Git).
- **Playbooks de pré et post-installation** (avec un membre de l'équipe) : serveur NFS et exports, clés SSH `ansible` et `root` pour le mode HA, purge des paquets OpenNebula à moitié installés pour pouvoir relancer après un échec, contrôles de fin.
- **Intégration de one-deploy** dans le dépôt de l'équipe (14/11/2025), ajustement de `ansible.cfg` et `requirements.yml` (tâche partagée par les cinq membres) ; **inventaires** all-in-one, cluster et cluster HA avec NFS (partagés).
- **Bridge Open vSwitch, routeur virtuel et LAN des tenants** (avec trois membres) : procédure de bascule de l'IP de management sur `br-ovs`, réseaux WAN des routeurs, appliances Virtual Router.
- **Outillage et pilotage** : hébergement du GitLab et du Taiga du projet (administration avec un membre), de Keycloak, Prometheus et Grafana ; coordination, répartition des tâches, suivi d'avancement, préparation des revues ; pour la revue de mi-parcours, scénarios de tests, critères de validation et démonstration (avec un membre).

Répartition tirée du rapport mensuel de novembre 2025 (membres anonymisés) :

| Tâche | Augustin | Membre A | Membre B | Membre C | Membre D |
|---|:-:|:-:|:-:|:-:|:-:|
| Intégration AWX | x | | | | |
| Intégration de one-deploy | x | x | x | x | x |
| Playbook de pré-installation | x | | x | | |
| Playbook de post-installation | x | | x | | |
| Inventaire all-in-one | x | | x | | |
| Inventaire cluster | x | | x | | |
| Inventaire cluster NFS | | x | | x | |
| Inventaire cluster HA | x | | x | | |
| Bridge Open vSwitch | x | x | x | | x |
| Routeur virtuel | x | x | x | | x |
| Création des LAN | x | x | x | | x |
| Création des tenants (Terraform) | | | x | | |
| Intégration Keycloak (branche dédiée, janvier 2026) | | | | x | |
| Administration GitLab et Taiga | x | | | x | |
| Documentation | | x | x | | x |
| Scénarios et playbooks de tests, rapports Allure | x | x | x | x | x |
| Poster | x | x | x | x | x |

La ligne Keycloak n'était attribuée à personne en novembre ; le travail a été fait ensuite sur une branche par le membre C.

## Licence

Code publié sous licence MIT (voir [LICENSE](LICENSE)), sauf les fichiers de `deploy/patches/`, dérivés de one-deploy et soumis comme lui à la licence Apache 2.0. Poster : © ESEO 2025, tous droits réservés.
