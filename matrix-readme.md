# 🚀 Déploiement Matrix Synapse Complet

Solution complète de déploiement d'un serveur Matrix basée sur [matrix-docker-ansible-deploy](https://github.com/spantaleev/matrix-docker-ansible-deploy) de Spantaleev.

## ✨ Fonctionnalités

### Core
- ✅ **Synapse** : Serveur Matrix complet
- ✅ **PostgreSQL** : Base de données optimisée avec backups automatiques
- ✅ **Redis** : Cache pour performances
- ✅ **Nginx** : Reverse proxy avec SSL Let's Encrypt
- ✅ **Element Web** : Client web intégré
- ✅ **Coturn** : Serveur TURN/STUN pour appels

### Sauvegardes
- 💾 **Backup automatique** quotidien (DB + médias + config)
- 💾 **Export/Import** PostgreSQL
- 💾 **Rotation** des backups (30 jours)
- 💾 **Restauration** guidée

### Modules (tous disponibles, à activer dans vars.yml)
- 🔐 **OIDC** : Authentification SSO (Keycloak, Azure AD, etc.)
- 🔐 **LDAP** : Intégration Active Directory
- 🌉 **Bridges** : Telegram, WhatsApp, Signal, Discord, Slack, etc.
- 🤖 **Bots** : Modération, ChatGPT, rappels, tickets
- 📹 **Jitsi** : Vidéoconférence intégrée
- 📊 **Monitoring** : Prometheus + Grafana
- 🛠️ **Admin** : Synapse Admin UI

## 📋 Prérequis

- Debian 11/12 ou Ubuntu 20.04/22.04
- 4 GB RAM minimum (8 GB recommandé)
- 20 GB stockage minimum
- Domaine avec accès DNS
- Ports 80, 443, 8448 ouverts

## 🚀 Installation Rapide

```bash
# 1. Télécharger le script
wget https://raw.githubusercontent.com/.../deploy-matrix-server.sh
chmod +x deploy-matrix-server.sh

# 2. Lancer l'installation
sudo ./deploy-matrix-server.sh

# 3. Suivre l'assistant
# - Entrer votre domaine (ex: example.com)
# - Confirmer le serveur Matrix (ex: matrix.example.com)
# - Entrer l'email admin
# - Choisir le username admin

# 4. Attendre le déploiement (15-30 minutes)
```

## 📁 Structure créée

```
/matrix/
├── matrix-docker-ansible-deploy/
│   └── inventory/
│       └── host_vars/
│           └── matrix.example.com/
│               └── vars.yml          # Configuration complète
│
/matrix-data/
├── synapse/                          # Données Synapse
├── postgres/                         # Base de données
├── media_store/                      # Médias uploadés
├── nginx/                           # Logs Nginx
└── redis/                           # Cache Redis

/matrix-backups/
├── postgres/                        # Backups DB
├── media/                          # Backups médias
├── config/                         # Backups configuration
└── data/                           # Backups données
```

## ⚙️ Configuration

### 1. Configuration de base (automatique)

Le script configure automatiquement :
- Synapse
- PostgreSQL
- Redis
- Nginx avec SSL
- Element Web
- Coturn

### 2. Activation de modules supplémentaires

Éditez `/matrix/matrix-docker-ansible-deploy/inventory/host_vars/matrix.DOMAIN/vars.yml` :

#### Activer OIDC (Keycloak exemple)
```yaml
# Décommentez et configurez :
matrix_synapse_oidc_enabled: true
matrix_synapse_oidc_providers:
  - idp_id: keycloak
    idp_name: "Keycloak SSO"
    issuer: "https://auth.example.com/realms/main"
    client_id: "matrix"
    client_secret: "YOUR_SECRET"
    scopes: ["openid", "profile", "email"]
    user_mapping_provider:
      config:
        localpart_template: "{{ user.preferred_username }}"
        display_name_template: "{{ user.name }}"
```

#### Activer Telegram Bridge
```yaml
matrix_mautrix_telegram_enabled: true
matrix_mautrix_telegram_api_id: YOUR_API_ID
matrix_mautrix_telegram_api_hash: YOUR_API_HASH
matrix_mautrix_telegram_bot_token: YOUR_BOT_TOKEN
```

#### Activer le monitoring
```yaml
matrix_prometheus_enabled: true
matrix_grafana_enabled: true
matrix_grafana_default_admin_password: "secure_password"
```

### 3. Appliquer les changements

```bash
cd /matrix/matrix-docker-ansible-deploy
ansible-playbook -i inventory/hosts setup.yml --tags=setup-all,start
```

## 💾 Sauvegardes

### Backup automatique

Configuré par défaut tous les jours à 3h du matin.

### Backup manuel

```bash
matrix-backup.sh
```

### Restauration

```bash
matrix-restore.sh
# Suivre l'assistant interactif
```

### Export/Import base de données

```bash
# Export
matrix-db-tools.sh export [fichier.sql]

# Import
matrix-db-tools.sh import fichier.sql.gz

# Statistiques
matrix-db-tools.sh stats

# Optimisation
matrix-db-tools.sh vacuum
```

## 🛠️ Gestion quotidienne

### Commandes de gestion

```bash
# Démarrer/Arrêter
matrix-manage.sh start
matrix-manage.sh stop
matrix-manage.sh restart

# Mise à jour
matrix-manage.sh update

# Logs
matrix-manage.sh logs

# Créer un utilisateur
matrix-manage.sh user-create username

# Donner les droits admin
matrix-manage.sh user-admin username

# Lister les salons
matrix-manage.sh room-list
```

### Monitoring

```bash
# État des services
docker ps | grep matrix

# Utilisation disque
du -sh /matrix-data/*

# Logs Synapse
tail -f /matrix-data/synapse/homeserver.log

# Métriques
curl http://localhost:9000/metrics
```

## 🔐 Configuration OIDC Complète

### Keycloak

1. Créer un client dans Keycloak :
   - Client ID: `matrix`
   - Client Protocol: `openid-connect`
   - Access Type: `confidential`
   - Valid Redirect URIs: `https://matrix.example.com/*`

2. Configurer les mappers :
   - `preferred_username` → `preferred_username`
   - `email` → `email`
   - `name` → `name`

3. Dans vars.yml :
```yaml
matrix_synapse_oidc_enabled: true
matrix_synapse_oidc_providers:
  - idp_id: keycloak
    idp_name: "Company SSO"
    discover: true
    issuer: "https://keycloak.example.com/realms/main"
    client_id: "matrix"
    client_secret: "secret-from-keycloak"
    scopes: ["openid", "profile", "email"]
    user_mapping_provider:
      config:
        localpart_template: "{{ user.preferred_username }}"
        display_name_template: "{{ user.name }}"
        email_template: "{{ user.email }}"
```

### Azure AD

```yaml
matrix_synapse_oidc_enabled: true
matrix_synapse_oidc_providers:
  - idp_id: azure
    idp_name: "Azure AD"
    issuer: "https://login.microsoftonline.com/TENANT_ID/v2.0"
    client_id: "APPLICATION_ID"
    client_secret: "CLIENT_SECRET"
    scopes: ["openid", "profile", "email"]
    authorization_endpoint: "https://login.microsoftonline.com/TENANT_ID/oauth2/v2.0/authorize"
    token_endpoint: "https://login.microsoftonline.com/TENANT_ID/oauth2/v2.0/token"
    userinfo_endpoint: "https://graph.microsoft.com/oidc/userinfo"
```

### Google Workspace

```yaml
matrix_synapse_oidc_enabled: true
matrix_synapse_oidc_providers:
  - idp_id: google
    idp_name: "Google"
    issuer: "https://accounts.google.com"
    client_id: "YOUR_CLIENT_ID.apps.googleusercontent.com"
    client_secret: "YOUR_CLIENT_SECRET"
    scopes: ["openid", "profile", "email"]
```

## 🌉 Bridges disponibles

| Bridge | Description | Config Variable |
|--------|-------------|-----------------|
| **Telegram** | Messages Telegram ↔ Matrix | `matrix_mautrix_telegram_enabled` |
| **WhatsApp** | WhatsApp ↔ Matrix | `matrix_mautrix_whatsapp_enabled` |
| **Signal** | Signal ↔ Matrix | `matrix_mautrix_signal_enabled` |
| **Discord** | Discord ↔ Matrix | `matrix_mautrix_discord_enabled` |
| **Slack** | Slack ↔ Matrix | `matrix_mautrix_slack_enabled` |
| **Facebook** | Messenger ↔ Matrix | `matrix_mautrix_facebook_enabled` |
| **Instagram** | Instagram DM ↔ Matrix | `matrix_mautrix_instagram_enabled` |
| **IRC** | IRC ↔ Matrix | `matrix_appservice_irc_enabled` |

## 🤖 Bots disponibles

| Bot | Description | Config Variable |
|-----|-------------|-----------------|
| **Mjolnir** | Modération | `matrix_bot_mjolnir_enabled` |
| **Draupnir** | Modération avancée | `matrix_bot_draupnir_enabled` |
| **ChatGPT** | Assistant IA | `matrix_bot_chatgpt_enabled` |
| **Reminder** | Rappels | `matrix_bot_matrix_reminder_bot_enabled` |
| **Honoroit** | Tickets support | `matrix_bot_honoroit_enabled` |
| **Buscarron** | Formulaire web | `matrix_bot_buscarron_enabled` |

## 📊 Modules additionnels

| Module | Description | Config Variable |
|--------|-------------|-----------------|
| **Jitsi** | Vidéoconférence | `matrix_jitsi_enabled` |
| **Dimension** | Gestionnaire d'intégrations | `matrix_dimension_enabled` |
| **Etherpad** | Documents collaboratifs | `matrix_etherpad_enabled` |
| **Synapse Admin** | Interface d'administration | `matrix_synapse_admin_enabled` |
| **Prometheus** | Monitoring | `matrix_prometheus_enabled` |
| **Grafana** | Dashboards | `matrix_grafana_enabled` |
| **Matrix Registration** | Page d'inscription | `matrix_registration_enabled` |

## 🔧 Optimisations

### Performance

```yaml
# Workers Synapse (pour serveurs > 4 CPU)
matrix_synapse_workers_enabled: true
matrix_synapse_workers_preset: one-of-each

# Cache Redis
matrix_redis_enabled: true

# Compression automatique
matrix_synapse_auto_compressor_enabled: true
```

### Stockage

```yaml
# S3 pour les médias
matrix_s3_media_store_enabled: true
matrix_s3_media_store_bucket_name: "matrix-media"
matrix_s3_media_store_aws_access_key: "KEY"
matrix_s3_media_store_aws_secret_key: "SECRET"
```

## 🚨 Dépannage

### Vérifier les services

```bash
docker ps -a | grep matrix
```

### Logs d'erreur

```bash
# Synapse
docker logs matrix-synapse

# PostgreSQL
docker logs matrix-postgres

# Nginx
docker logs matrix-nginx-proxy
```

### Problèmes courants

#### Certificat SSL non généré
```bash
# Forcer le renouvellement
docker exec matrix-nginx-proxy certbot renew --force-renewal
```

#### Federation non fonctionnelle
```bash
# Tester la federation
curl https://matrix.example.com:8448/_matrix/federation/v1/version
```

#### Utilisateur bloqué
```bash
# Débloquer
docker exec matrix-postgres psql -U matrix synapse -c \
  "UPDATE users SET deactivated = 0 WHERE name = '@user:domain';"
```

## 📈 Monitoring

### Prometheus metrics
- http://localhost:9000/metrics (Synapse)
- http://localhost:9100/metrics (Node)
- http://localhost:9187/metrics (PostgreSQL)

### Grafana dashboards
- http://matrix.example.com/grafana
- Login: admin / [password dans vars.yml]

## 🔒 Sécurité

### Firewall (automatique)
- 22/tcp : SSH
- 80/tcp : HTTP
- 443/tcp : HTTPS  
- 8448/tcp : Federation
- 3478/tcp+udp : TURN
- 49152-49172/udp : TURN range

### Fail2ban (automatique)
- Protection contre brute force
- Ban 1h après 5 échecs

### Recommandations
- Changer régulièrement les mots de passe
- Activer 2FA pour les admins
- Limiter les inscriptions
- Surveiller les logs
- Backups réguliers

## 📚 Documentation

- [Matrix.org](https://matrix.org)
- [Synapse Docs](https://matrix-org.github.io/synapse)
- [matrix-docker-ansible-deploy](https://github.com/spantaleev/matrix-docker-ansible-deploy)
- [Element Docs](https://element.io/help)

## 🆘 Support

### Logs complets
```bash
/matrix-data/synapse/homeserver.log
```

### État du déploiement
```bash
cat /root/matrix-deployment-report.txt
```

### Credentials
```bash
cat /root/matrix-credentials.txt
```

---

**Note** : Ce déploiement est basé sur le projet excellent de Slavi Pantaleev. Tous les crédits lui reviennent pour le système Ansible.