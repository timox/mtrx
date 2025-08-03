# 🚀 Scripts d'Initialisation VM Debian pour Docker

## 📋 Vue d'ensemble

Ces scripts configurent automatiquement une VM Debian fraîche sur VMware avec :
- ✅ **Docker déplacé sur `/data/docker`**
- ✅ **IP statique configurée**
- ✅ **Sauvegardes automatiques**
- ✅ **Exécution unique** (protection contre ré-exécution)
- ✅ **Sécurité renforcée** (firewall, fail2ban, SSH durci)
- ✅ **Monitoring et outils** (ctop, lazydocker, dive)
- ✅ **Optimisations VMware**

## 📦 Fichiers fournis

1. **`debian-vm-init.sh`** - Script principal d'initialisation (complet)
2. **`cloud-init.yaml`** - Configuration cloud-init (automatisation)
3. **`README-VM-INIT.md`** - Ce guide

## 🔧 Méthode 1 : Script Bash (Recommandé)

### Prérequis
- VM Debian 11 ou 12 fraîchement installée
- Accès root
- Connexion Internet
- Au moins 20 GB d'espace disque

### Configuration avant exécution

Éditez les variables au début du script :

```bash
# Configuration réseau
NETWORK_INTERFACE="ens192"      # Interface VMware (vérifier avec: ip link)
STATIC_IP="192.168.1.100"       # Votre IP souhaitée
NETMASK="255.255.255.0"         
GATEWAY="192.168.1.1"           
DNS1="8.8.8.8"                  
DNS2="8.8.4.4"                  
HOSTNAME="docker-vm"             

# Configuration Docker
DOCKER_DATA_PATH="/data/docker"  # Ne pas modifier
DATA_DISK="/dev/sdb"             # Disque additionnel (optionnel)
```

### Installation

```bash
# 1. Copier le script sur la VM
scp debian-vm-init.sh root@VM_IP:/root/

# 2. Se connecter à la VM
ssh root@VM_IP

# 3. Rendre exécutable
chmod +x debian-vm-init.sh

# 4. Éditer la configuration
nano debian-vm-init.sh
# Modifier les variables en haut du fichier

# 5. Exécuter
./debian-vm-init.sh

# 6. Suivre les instructions
# Le script proposera un redémarrage à la fin
```

### Protection contre ré-exécution

Le script créé un fichier `/etc/vm-init.completed` après succès.
Si vous devez réexécuter :

```bash
rm /etc/vm-init.completed
./debian-vm-init.sh
```

## 🌩️ Méthode 2 : Cloud-init (Automatisation)

### Pour VMware vSphere avec cloud-init

1. **Préparer l'image**
   ```bash
   # Sur votre machine locale
   # Créer l'ISO cloud-init
   genisoimage -output cloud-init.iso -volid cidata -joliet -rock user-data meta-data
   ```

2. **Attacher l'ISO à la VM**
   - Dans vSphere, attacher l'ISO au CD-ROM de la VM
   - Démarrer la VM

3. **Ou utiliser Customization Specification**
   - Créer une spec dans vSphere
   - Coller le contenu de `cloud-init.yaml`

## 📁 Structure créée

```
/
├── data/
│   ├── docker/           # Données Docker (déplacées de /var/lib/docker)
│   ├── backups/          # Sauvegardes automatiques
│   │   ├── docker/       # Backups volumes Docker
│   │   ├── system/       # Backups système
│   │   └── databases/    # Backups bases de données
│   ├── applications/     # Docker-compose des apps
│   └── logs/            # Logs centralisés
│
├── usr/local/bin/
│   ├── backup-docker.sh     # Script de backup
│   ├── backup-system.sh     # Backup système
│   ├── restore-docker.sh    # Restauration
│   ├── docker-health.sh     # Monitoring
│   ├── ctop                 # Monitoring Docker
│   ├── lazydocker          # UI Docker
│   └── dive                # Analyse images
│
└── etc/
    ├── docker/daemon.json   # Config Docker optimisée
    ├── vm-init.completed    # Flag anti-ré-exécution
    └── motd                 # Message du jour

```

## ⚙️ Configurations appliquées

### Docker
- **Data** : `/data/docker` au lieu de `/var/lib/docker`
- **Logs** : Rotation automatique (10 fichiers de 100MB)
- **BuildKit** : Activé pour builds optimisés
- **Live-restore** : Conteneurs survivent au restart Docker

### Réseau
- **IP statique** : Configurée via Netplan ou /etc/network/interfaces
- **Firewall UFW** : Ports 22, 80, 443, 8080 ouverts
- **Docker + UFW** : Règles compatibles configurées

### Sauvegardes
- **Automatiques** : Tous les jours à 2h du matin
- **Rétention** : 30 jours
- **Types** :
  - Volumes Docker
  - Conteneurs
  - Configuration système
  - Liste des paquets

### Sécurité
- **SSH** : Durci (pas de root password, max 3 tentatives)
- **Fail2ban** : Protection contre brute-force
- **UFW** : Firewall activé
- **Updates** : Mises à jour auto de sécurité
- **Sysctl** : Optimisations kernel sécurité

## 🛠️ Commandes utiles après installation

### Monitoring
```bash
# État général Docker
docker-health

# Monitoring temps réel
ctop

# Interface Docker
lazydocker

# Analyser une image
dive <image_name>
```

### Sauvegardes
```bash
# Backup manuel immédiat
backup-now
# ou
/usr/local/bin/backup-docker.sh

# Voir les backups
ls -lah /data/backups/docker/

# Restaurer
/usr/local/bin/restore-docker.sh
```

### Alias disponibles
```bash
d       # docker
dc      # docker-compose
dps     # docker ps
dpsa    # docker ps -a
dlog    # docker logs -f
dexec   # docker exec -it
dsh <container>  # Shell dans un conteneur
dclean  # Nettoyer Docker complètement
```

## 🔍 Vérifications post-installation

```bash
# Vérifier Docker
docker info | grep "Docker Root Dir"
# Doit afficher: /data/docker

# Vérifier l'IP
ip addr show | grep inet
# Doit afficher votre IP statique

# Vérifier les services
systemctl status docker
systemctl status ufw
systemctl status fail2ban

# Vérifier les backups
crontab -l
# Doit montrer les tâches de backup

# Rapport complet
cat /root/vm-init-report.txt
```

## 🚨 Dépannage

### Le script refuse de s'exécuter
```bash
# Vérifier si déjà exécuté
cat /etc/vm-init.completed

# Forcer la ré-exécution
rm /etc/vm-init.completed
rm /var/run/vm-init.lock
```

### Docker ne démarre pas
```bash
# Vérifier les logs
journalctl -u docker -n 100

# Vérifier le lien symbolique
ls -la /var/lib/docker
# Doit pointer vers /data/docker
```

### Pas de connectivité réseau
```bash
# Vérifier l'interface
ip link show

# Reconfigurer si nécessaire
nano /etc/network/interfaces
systemctl restart networking
```

### Espace disque
```bash
# Vérifier l'espace
df -h /data

# Nettoyer Docker si nécessaire
docker system prune -af --volumes
```

## 📊 Optimisations VMware appliquées

- **VMware Tools** : Installé automatiquement
- **Kernel** : `transparent_hugepage=never`
- **Swappiness** : Réduit à 10
- **Services inutiles** : Désactivés (bluetooth, cups, avahi)
- **I/O Scheduler** : Optimisé pour virtualisation

## 🔒 Sécurité - À faire après installation

1. **Changer le mot de passe root**
   ```bash
   passwd
   ```

2. **Créer un utilisateur non-root**
   ```bash
   adduser dockeradmin
   usermod -aG sudo,docker dockeradmin
   ```

3. **Configurer les clés SSH**
   ```bash
   ssh-keygen -t ed25519
   # Puis ajouter votre clé publique dans ~/.ssh/authorized_keys
   ```

4. **Désactiver l'authentification par mot de passe SSH**
   ```bash
   nano /etc/ssh/sshd_config.d/99-hardening.conf
   # PasswordAuthentication no
   systemctl restart sshd
   ```

## 📈 Monitoring avec Prometheus (Optionnel)

```yaml
# docker-compose.yml pour monitoring
version: '3.8'
services:
  node-exporter:
    image: prom/node-exporter:latest
    ports:
      - "9100:9100"
    restart: unless-stopped
    
  cadvisor:
    image: gcr.io/cadvisor/cadvisor:latest
    ports:
      - "9080:8080"
    volumes:
      - /:/rootfs:ro
      - /var/run:/var/run:ro
      - /sys:/sys:ro
      - /data/docker:/var/lib/docker:ro
    restart: unless-stopped
```

## 📝 Logs

- **Script init** : `/var/log/vm-init.log`
- **Backups** : `/var/log/backup-docker.log`
- **Docker** : `journalctl -u docker`
- **Système** : `/var/log/syslog`

## 🎯 Checklist finale

- [ ] Script exécuté avec succès
- [ ] IP statique fonctionnelle
- [ ] Docker sur `/data/docker`
- [ ] Backups programmés
- [ ] Firewall actif
- [ ] Mot de passe root changé
- [ ] Utilisateur non-root créé
- [ ] Clés SSH configurées
- [ ] Applications Docker déployées
- [ ] Premier backup testé

## 📚 Ressources

- [Documentation Docker](https://docs.docker.com)
- [Best Practices VMware](https://www.vmware.com/techpapers)
- [Debian Security](https://www.debian.org/security/)

---

**Note** : Ce script a été conçu pour Debian 11/12 sur VMware ESXi/vSphere. Pour d'autres hyperviseurs (Proxmox, Hyper-V), certains ajustements peuvent être nécessaires.