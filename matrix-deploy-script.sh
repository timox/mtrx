#!/bin/bash

# =====================================================
# SCRIPT DE DÉPLOIEMENT MATRIX SYNAPSE COMPLET
# Basé sur matrix-docker-ansible-deploy de Spantaleev
# =====================================================

set -e

# =====================================
# CONFIGURATION
# =====================================

# Domaine et configuration de base
MATRIX_DOMAIN=""                    # Votre domaine (ex: example.com)
MATRIX_SERVER_NAME=""               # Serveur Matrix (ex: matrix.example.com)
MATRIX_ADMIN_EMAIL=""               # Email administrateur
MATRIX_ADMIN_USER=""                # Username admin Matrix

# Chemins
MATRIX_BASE_PATH="/matrix"          # Chemin d'installation
MATRIX_PLAYBOOK_PATH="${MATRIX_BASE_PATH}/matrix-docker-ansible-deploy"
MATRIX_DATA_PATH="/matrix-data"     # Données Matrix
BACKUP_PATH="/matrix-backups"       # Sauvegardes

# Versions
ANSIBLE_VERSION="2.16.3"
PLAYBOOK_BRANCH="master"            # Branche du playbook à utiliser

# Configuration backup
BACKUP_SCHEDULE="0 3 * * *"         # Cron pour backup quotidien
BACKUP_RETENTION_DAYS=30            # Rétention des backups
BACKUP_ENCRYPTION=false             # Chiffrer les backups
BACKUP_ENCRYPTION_KEY=""            # Clé de chiffrement

# Couleurs
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

# =====================================
# FONCTIONS UTILITAIRES
# =====================================

log() { echo -e "${BLUE}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_section() {
    echo -e "\n${MAGENTA}========================================${NC}"
    echo -e "${MAGENTA}$1${NC}"
    echo -e "${MAGENTA}========================================${NC}"
}

# Vérifier si root
check_root() {
    if [ "$EUID" -ne 0 ]; then
        log_error "Ce script doit être exécuté en root!"
        exit 1
    fi
}

# =====================================
# INSTALLATION DES PRÉREQUIS
# =====================================

install_prerequisites() {
    log_section "INSTALLATION DES PRÉREQUIS"
    
    # Mise à jour système
    log "Mise à jour du système..."
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
    
    # Installation des paquets nécessaires
    log "Installation des paquets requis..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        curl \
        wget \
        git \
        python3 \
        python3-pip \
        python3-venv \
        python3-setuptools \
        python3-wheel \
        python3-docker \
        python3-dnspython \
        python3-passlib \
        python3-jmespath \
        build-essential \
        libssl-dev \
        libffi-dev \
        python3-dev \
        pwgen \
        jq \
        postgresql-client \
        ufw \
        fail2ban \
        certbot \
        rsync \
        unzip
    
    # Installation Docker si nécessaire
    if ! command -v docker &> /dev/null; then
        log "Installation de Docker..."
        curl -fsSL https://get.docker.com | sh
        systemctl enable docker
        systemctl start docker
    fi
    
    # Installation Ansible dans un environnement virtuel
    log "Installation d'Ansible ${ANSIBLE_VERSION}..."
    python3 -m venv /opt/ansible-venv
    source /opt/ansible-venv/bin/activate
    pip install --upgrade pip
    pip install ansible==${ANSIBLE_VERSION} ansible-core jmespath dnspython passlib
    deactivate
    
    # Créer un lien symbolique pour ansible
    ln -sf /opt/ansible-venv/bin/ansible /usr/local/bin/ansible
    ln -sf /opt/ansible-venv/bin/ansible-playbook /usr/local/bin/ansible-playbook
    
    log_success "Prérequis installés"
}

# =====================================
# CONFIGURATION INTERACTIVE
# =====================================

configure_matrix() {
    log_section "CONFIGURATION MATRIX"
    
    echo -e "${CYAN}Configuration du serveur Matrix${NC}"
    echo ""
    
    # Domaine
    while [ -z "$MATRIX_DOMAIN" ]; do
        read -p "Domaine principal (ex: example.com): " MATRIX_DOMAIN
    done
    
    # Serveur Matrix
    read -p "Sous-domaine Matrix (défaut: matrix.${MATRIX_DOMAIN}): " MATRIX_SERVER_NAME
    MATRIX_SERVER_NAME=${MATRIX_SERVER_NAME:-matrix.${MATRIX_DOMAIN}}
    
    # Email admin
    while [ -z "$MATRIX_ADMIN_EMAIL" ]; do
        read -p "Email administrateur: " MATRIX_ADMIN_EMAIL
    done
    
    # Username admin
    read -p "Username administrateur Matrix (défaut: admin): " MATRIX_ADMIN_USER
    MATRIX_ADMIN_USER=${MATRIX_ADMIN_USER:-admin}
    
    # Confirmation
    echo ""
    echo -e "${YELLOW}=== Configuration résumée ===${NC}"
    echo "Domaine: $MATRIX_DOMAIN"
    echo "Serveur Matrix: $MATRIX_SERVER_NAME"
    echo "Email admin: $MATRIX_ADMIN_EMAIL"
    echo "Username admin: $MATRIX_ADMIN_USER"
    echo ""
    read -p "Confirmer? (y/N): " -n 1 -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_error "Configuration annulée"
        exit 1
    fi
}

# =====================================
# TÉLÉCHARGEMENT DU PLAYBOOK
# =====================================

download_playbook() {
    log_section "TÉLÉCHARGEMENT DU PLAYBOOK ANSIBLE"
    
    # Créer les répertoires
    mkdir -p "$MATRIX_BASE_PATH"
    mkdir -p "$MATRIX_DATA_PATH"
    mkdir -p "$BACKUP_PATH"
    
    # Cloner le repository
    if [ -d "$MATRIX_PLAYBOOK_PATH" ]; then
        log "Mise à jour du playbook existant..."
        cd "$MATRIX_PLAYBOOK_PATH"
        git pull
    else
        log "Clonage du playbook..."
        cd "$MATRIX_BASE_PATH"
        git clone https://github.com/spantaleev/matrix-docker-ansible-deploy.git
        cd "$MATRIX_PLAYBOOK_PATH"
        git checkout "$PLAYBOOK_BRANCH"
    fi
    
    # Créer le répertoire d'inventaire
    mkdir -p inventory/host_vars/matrix.$MATRIX_DOMAIN
    
    log_success "Playbook téléchargé"
}

# =====================================
# GÉNÉRATION DE LA CONFIGURATION
# =====================================

generate_inventory() {
    log_section "GÉNÉRATION DE L'INVENTAIRE ANSIBLE"
    
    # Créer le fichier hosts
    cat > inventory/hosts << EOF
[matrix_servers]
matrix.$MATRIX_DOMAIN ansible_host=$MATRIX_SERVER_NAME ansible_connection=local ansible_python_interpreter=/usr/bin/python3
EOF
    
    log_success "Inventaire créé"
}

generate_vars() {
    log_section "GÉNÉRATION DE LA CONFIGURATION VARS.YML"
    
    # Générer des mots de passe sécurisés
    POSTGRES_PASSWORD=$(pwgen -s 32 1)
    REDIS_PASSWORD=$(pwgen -s 32 1)
    MATRIX_REGISTRATION_SHARED_SECRET=$(pwgen -s 64 1)
    MATRIX_MACAROON_SECRET_KEY=$(pwgen -s 64 1)
    MATRIX_FORM_SECRET=$(pwgen -s 64 1)
    
    # Créer le fichier vars.yml complet avec TOUS les modules
    cat > inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml << 'EOF'
---
# =====================================================
# CONFIGURATION MATRIX COMPLÈTE
# =====================================================
# Tous les modules sont listés. 
# Décommentez ceux que vous souhaitez activer.
# =====================================================

# =====================================
# CONFIGURATION DE BASE (OBLIGATOIRE)
# =====================================

# Domaine principal
matrix_domain: 'MATRIX_DOMAIN_PLACEHOLDER'

# Serveur Matrix
matrix_server_fqn_matrix: 'MATRIX_SERVER_PLACEHOLDER'

# SSL Let's Encrypt
matrix_ssl_lets_encrypt_support_email: 'MATRIX_EMAIL_PLACEHOLDER'
matrix_ssl_retrieval_method: lets-encrypt

# Administrateur Matrix
matrix_admin: 'MATRIX_ADMIN_PLACEHOLDER'

# Chemins de base
matrix_base_data_path: "/matrix-data"
matrix_static_files_base_path: "{{ matrix_base_data_path }}/static-files"

# =====================================
# BASE DE DONNÉES POSTGRESQL
# =====================================

# PostgreSQL - Configuration principale
devture_postgres_enabled: true
devture_postgres_connection_password: 'POSTGRES_PASSWORD_PLACEHOLDER'
devture_postgres_backup_enabled: true
devture_postgres_backup_schedule: '@daily'
devture_postgres_backup_keep_days: 30
devture_postgres_backup_path: "/matrix-backups/postgres"

# Version PostgreSQL
devture_postgres_version: 16

# Optimisations PostgreSQL
devture_postgres_max_connections: 200
devture_postgres_shared_buffers: 256MB
devture_postgres_effective_cache_size: 1GB
devture_postgres_maintenance_work_mem: 64MB
devture_postgres_work_mem: 4MB

# =====================================
# REDIS (CACHE)
# =====================================

matrix_redis_enabled: true
matrix_redis_connection_password: 'REDIS_PASSWORD_PLACEHOLDER'

# =====================================
# SYNAPSE - SERVEUR MATRIX
# =====================================

matrix_synapse_enabled: true
matrix_synapse_container_image_self_build: false

# Configuration Synapse
matrix_synapse_max_upload_size_mb: 100
matrix_synapse_url_preview_enabled: true
matrix_synapse_enable_registration: false
matrix_synapse_enable_registration_captcha: false
matrix_synapse_registration_shared_secret: 'REGISTRATION_SECRET_PLACEHOLDER'
matrix_synapse_macaroon_secret_key: 'MACAROON_SECRET_PLACEHOLDER'
matrix_synapse_form_secret: 'FORM_SECRET_PLACEHOLDER'

# Rétention des messages
matrix_synapse_message_retention_policy:
  max_lifetime: 365d  # Garder les messages 1 an maximum

# Workers Synapse (décommentez pour activer)
# matrix_synapse_workers_enabled: true
# matrix_synapse_workers_preset: one-of-each
# matrix_synapse_workers_client_reader_count: 2
# matrix_synapse_workers_federation_sender_count: 2

# Fédération
matrix_synapse_federation_enabled: true
matrix_synapse_allow_public_rooms_over_federation: true

# Limite de rate
matrix_synapse_rc_message:
  per_second: 10
  burst_count: 50

matrix_synapse_rc_registration:
  per_second: 0.17
  burst_count: 3

# Métriques Prometheus
matrix_synapse_metrics_enabled: true
matrix_prometheus_enabled: true

# =====================================
# NGINX PROXY
# =====================================

matrix_nginx_proxy_enabled: true
matrix_nginx_proxy_https_enabled: true
matrix_nginx_proxy_ssl_protocols: "TLSv1.2 TLSv1.3"

# Taille max des uploads
matrix_nginx_proxy_proxy_matrix_client_api_client_max_body_size_mb: 100

# Headers de sécurité
matrix_nginx_proxy_add_headers_custom: |
  add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;
  add_header X-Content-Type-Options nosniff always;
  add_header X-Frame-Options SAMEORIGIN always;
  add_header X-XSS-Protection "1; mode=block" always;
  add_header Referrer-Policy "strict-origin-when-cross-origin" always;

# =====================================
# ELEMENT WEB (CLIENT WEB)
# =====================================

matrix_client_element_enabled: true
matrix_client_element_container_image_self_build: false
matrix_client_element_brand: "Element"

# Configuration Element
matrix_client_element_default_server_name: "{{ matrix_domain }}"
matrix_client_element_default_hs_url: "https://{{ matrix_server_fqn_matrix }}"
matrix_client_element_default_is_url: "https://{{ matrix_server_fqn_matrix }}"

# Thème Element
matrix_client_element_default_theme: 'light'  # light, dark, or custom

# Jitsi pour les appels vidéo
matrix_client_element_jitsi_preferred_domain: 'meet.jit.si'

# =====================================
# AUTHENTIFICATION (OIDC)
# =====================================

# OpenID Connect (décommentez et configurez si nécessaire)
# matrix_synapse_oidc_enabled: true
# matrix_synapse_oidc_providers:
#   - idp_id: keycloak
#     idp_name: "Keycloak SSO"
#     idp_icon: "mxc://example.com/icon.png"
#     discover: true
#     issuer: "https://auth.example.com/realms/main"
#     client_id: "matrix"
#     client_secret: "YOUR_CLIENT_SECRET"
#     scopes: ["openid", "profile", "email"]
#     authorization_endpoint: "https://auth.example.com/realms/main/protocol/openid-connect/auth"
#     token_endpoint: "https://auth.example.com/realms/main/protocol/openid-connect/token"
#     userinfo_endpoint: "https://auth.example.com/realms/main/protocol/openid-connect/userinfo"
#     user_mapping_provider:
#       config:
#         subject_claim: "sub"
#         localpart_template: "{{ user.preferred_username }}"
#         display_name_template: "{{ user.name }}"
#         email_template: "{{ user.email }}"
#     backchannel_logout_enabled: true
#     allow_existing_users: true

# LDAP (décommentez et configurez si nécessaire)
# matrix_synapse_ext_password_provider_ldap_enabled: true
# matrix_synapse_ext_password_provider_ldap_uri: "ldap://ldap.example.com:389"
# matrix_synapse_ext_password_provider_ldap_start_tls: true
# matrix_synapse_ext_password_provider_ldap_base: "ou=users,dc=example,dc=com"
# matrix_synapse_ext_password_provider_ldap_attributes_uid: "uid"
# matrix_synapse_ext_password_provider_ldap_attributes_mail: "mail"
# matrix_synapse_ext_password_provider_ldap_attributes_name: "cn"
# matrix_synapse_ext_password_provider_ldap_bind_dn: "cn=admin,dc=example,dc=com"
# matrix_synapse_ext_password_provider_ldap_bind_password: "ldap_password"
# matrix_synapse_ext_password_provider_ldap_filter: "(objectClass=person)"

# =====================================
# BRIDGES (PASSERELLES)
# =====================================

# Telegram Bridge (décommentez pour activer)
# matrix_mautrix_telegram_enabled: true
# matrix_mautrix_telegram_api_id: YOUR_API_ID
# matrix_mautrix_telegram_api_hash: YOUR_API_HASH
# matrix_mautrix_telegram_bot_token: YOUR_BOT_TOKEN

# WhatsApp Bridge (décommentez pour activer)
# matrix_mautrix_whatsapp_enabled: true
# matrix_mautrix_whatsapp_bridge_admin_only: false

# Signal Bridge (décommentez pour activer)
# matrix_mautrix_signal_enabled: true
# matrix_mautrix_signal_bridge_admin_only: false

# Discord Bridge (décommentez pour activer)
# matrix_mautrix_discord_enabled: true
# matrix_mautrix_discord_bridge_admin_only: false

# Slack Bridge (décommentez pour activer)
# matrix_mautrix_slack_enabled: true
# matrix_mautrix_slack_appservice_token: YOUR_TOKEN
# matrix_mautrix_slack_homeserver_token: YOUR_TOKEN

# Facebook Messenger Bridge (décommentez pour activer)
# matrix_mautrix_facebook_enabled: true
# matrix_mautrix_facebook_bridge_admin_only: false

# Instagram Bridge (décommentez pour activer)
# matrix_mautrix_instagram_enabled: true
# matrix_mautrix_instagram_bridge_admin_only: false

# IRC Bridge (décommentez pour activer)
# matrix_appservice_irc_enabled: true
# matrix_appservice_irc_ircService_servers:
#   irc.libera.chat:
#     name: "Libera Chat"
#     port: 6697
#     ssl: true

# Email Bridge (décommentez pour activer)
# matrix_email2matrix_enabled: true

# =====================================
# BOTS
# =====================================

# Bot Mjolnir (modération) - décommentez pour activer
# matrix_bot_mjolnir_enabled: true
# matrix_bot_mjolnir_access_token: "YOUR_ACCESS_TOKEN"
# matrix_bot_mjolnir_management_room: "#moderators:{{ matrix_domain }}"

# Bot Draupnir (modération avancée) - décommentez pour activer
# matrix_bot_draupnir_enabled: true
# matrix_bot_draupnir_access_token: "YOUR_ACCESS_TOKEN"

# Bot Go-NEB (bot multifonction) - décommentez pour activer
# matrix_bot_go_neb_enabled: true

# Bot Matrix Reminder (rappels) - décommentez pour activer
# matrix_bot_matrix_reminder_bot_enabled: true
# matrix_bot_matrix_reminder_bot_matrix_user_password: "{{ lookup('password', '/dev/null length=32') }}"

# Bot Honoroit (tickets support) - décommentez pour activer
# matrix_bot_honoroit_enabled: true
# matrix_bot_honoroit_password: "{{ lookup('password', '/dev/null length=32') }}"

# Bot Buscarron (formulaire web vers Matrix) - décommentez pour activer
# matrix_bot_buscarron_enabled: true
# matrix_bot_buscarron_password: "{{ lookup('password', '/dev/null length=32') }}"

# Bot ChatGPT (décommentez pour activer)
# matrix_bot_chatgpt_enabled: true
# matrix_bot_chatgpt_openai_api_key: "YOUR_OPENAI_API_KEY"
# matrix_bot_chatgpt_matrix_bot_username: "chatgpt"

# =====================================
# VOIP / APPELS
# =====================================

# Coturn (TURN/STUN server) - Recommandé pour les appels
matrix_coturn_enabled: true
matrix_coturn_turn_external_ip_address: "{{ ansible_host }}"
matrix_coturn_turn_udp_min_port: 49152
matrix_coturn_turn_udp_max_port: 49172
matrix_coturn_turn_static_auth_secret: "{{ matrix_synapse_macaroon_secret_key }}"

# Jitsi Meet (vidéoconférence) - décommentez pour activer
# matrix_jitsi_enabled: true
# matrix_jitsi_jibri_recorder_password: "{{ lookup('password', '/dev/null length=32') }}"
# matrix_jitsi_jibri_xmpp_password: "{{ lookup('password', '/dev/null length=32') }}"
# matrix_jitsi_jicofo_auth_password: "{{ lookup('password', '/dev/null length=32') }}"
# matrix_jitsi_jvb_auth_password: "{{ lookup('password', '/dev/null length=32') }}"

# =====================================
# OUTILS D'ADMINISTRATION
# =====================================

# Synapse Admin (interface d'administration) - décommentez pour activer
# matrix_synapse_admin_enabled: true

# Prometheus & Grafana (monitoring) - décommentez pour activer
# matrix_prometheus_enabled: true
# matrix_prometheus_node_exporter_enabled: true
# matrix_prometheus_postgres_exporter_enabled: true
# matrix_grafana_enabled: true
# matrix_grafana_anonymous_access: false
# matrix_grafana_default_admin_user: admin
# matrix_grafana_default_admin_password: "{{ lookup('password', '/dev/null length=32') }}"

# Dimension (intégrations) - décommentez pour activer
# matrix_dimension_enabled: true
# matrix_dimension_admins:
#   - "@admin:{{ matrix_domain }}"

# Etherpad (documents collaboratifs) - décommentez pour activer
# matrix_etherpad_enabled: true
# matrix_etherpad_admin_username: admin
# matrix_etherpad_admin_password: "{{ lookup('password', '/dev/null length=32') }}"

# =====================================
# MEDIA & STOCKAGE
# =====================================

# Matrix Media Repo (gestionnaire de médias avancé) - décommentez pour activer
# matrix_media_repo_enabled: true

# Sygnal (serveur de notifications push) - décommentez pour activer
# matrix_sygnal_enabled: true

# Ma1sd (serveur d'identité) - décommentez pour activer
# matrix_ma1sd_enabled: true

# S3 Storage (pour médias) - décommentez et configurez si nécessaire
# matrix_s3_media_store_enabled: true
# matrix_s3_media_store_bucket_name: "matrix-media"
# matrix_s3_media_store_aws_access_key: "YOUR_ACCESS_KEY"
# matrix_s3_media_store_aws_secret_key: "YOUR_SECRET_KEY"
# matrix_s3_media_store_region: "eu-west-1"

# =====================================
# SÉCURITÉ
# =====================================

# Fail2ban
matrix_fail2ban_enabled: true
matrix_fail2ban_bantime: 3600
matrix_fail2ban_maxretry: 5
matrix_fail2ban_findtime: 600

# Rate limiting
matrix_synapse_rc_login:
  address:
    per_second: 0.17
    burst_count: 3
  account:
    per_second: 0.17
    burst_count: 3
  failed_attempts:
    per_second: 0.17
    burst_count: 3

# =====================================
# AUTRES SERVICES
# =====================================

# Synapse Auto Compressor (compression automatique de la DB) - décommentez pour activer
# matrix_synapse_auto_compressor_enabled: true

# Matrix Corporal (gestion centralisée des utilisateurs) - décommentez pour activer
# matrix_corporal_enabled: true
# matrix_corporal_policy_provider_config: |
#   {
#     "Type": "static",
#     "Static": {
#       "Users": []
#     }
#   }

# Matrix Registration (page d'inscription) - décommentez pour activer
# matrix_registration_enabled: true
# matrix_registration_admin_secret: "{{ lookup('password', '/dev/null length=64') }}"
# matrix_registration_tokens:
#   - token: "token1"
#     uses_allowed: 5
#     expiration_date: "2024-12-31"

# Hydrogen (client web léger) - décommentez pour activer
# matrix_client_hydrogen_enabled: true

# Cinny (client web moderne) - décommentez pour activer
# matrix_client_cinny_enabled: true

# =====================================
# CONFIGURATION AVANCÉE
# =====================================

# Taille des thumbnails
matrix_synapse_max_thumbnail_generators: 10
matrix_synapse_media_store_path: "{{ matrix_synapse_media_store_path }}"

# Configuration des logs
matrix_synapse_log_level: "INFO"
matrix_synapse_storage_sql_log_level: "INFO"
matrix_synapse_root_log_level: "INFO"

# Personnalisation
matrix_synapse_enable_group_creation: true
matrix_synapse_enable_room_list_search: true
matrix_synapse_encryption_enabled_by_default_for_room_type: "invite"

# =====================================
# VARIABLES PERSONNALISÉES
# =====================================

# Ajoutez vos propres variables ici si nécessaire

EOF
    
    # Remplacer les placeholders
    sed -i "s/MATRIX_DOMAIN_PLACEHOLDER/${MATRIX_DOMAIN}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/MATRIX_SERVER_PLACEHOLDER/${MATRIX_SERVER_NAME}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/MATRIX_EMAIL_PLACEHOLDER/${MATRIX_ADMIN_EMAIL}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/MATRIX_ADMIN_PLACEHOLDER/@${MATRIX_ADMIN_USER}:${MATRIX_DOMAIN}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/POSTGRES_PASSWORD_PLACEHOLDER/${POSTGRES_PASSWORD}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/REDIS_PASSWORD_PLACEHOLDER/${REDIS_PASSWORD}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/REGISTRATION_SECRET_PLACEHOLDER/${MATRIX_REGISTRATION_SHARED_SECRET}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/MACAROON_SECRET_PLACEHOLDER/${MATRIX_MACAROON_SECRET_KEY}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    sed -i "s/FORM_SECRET_PLACEHOLDER/${MATRIX_FORM_SECRET}/g" inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
    
    log_success "Configuration vars.yml générée"
    log_warning "Éditez inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml pour activer les modules souhaités"
}

# =====================================
# SCRIPTS DE SAUVEGARDE
# =====================================

create_backup_scripts() {
    log_section "CRÉATION DES SCRIPTS DE SAUVEGARDE"
    
    # Script de backup principal
    cat > /usr/local/bin/matrix-backup.sh << 'BACKUP_SCRIPT'
#!/bin/bash

# Configuration
BACKUP_DIR="/matrix-backups"
DATE=$(date +%Y%m%d_%H%M%S)
RETENTION_DAYS=30
MATRIX_PATH="/matrix/matrix-docker-ansible-deploy"

# Couleurs
GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}[BACKUP] Démarrage sauvegarde Matrix - $(date)${NC}"

# Créer les répertoires
mkdir -p "$BACKUP_DIR"/{postgres,media,data,config}

cd "$MATRIX_PATH"

# 1. Backup PostgreSQL
echo "Sauvegarde PostgreSQL..."
ansible-playbook -i inventory/hosts setup.yml --tags=backup-postgres

# Alternative: Backup manuel PostgreSQL
docker exec matrix-postgres pg_dumpall -U matrix | gzip > "$BACKUP_DIR/postgres/matrix_db_${DATE}.sql.gz"

# 2. Backup des médias
echo "Sauvegarde des médias..."
tar czf "$BACKUP_DIR/media/matrix_media_${DATE}.tar.gz" \
    -C /matrix-data/media_store .

# 3. Backup de la configuration
echo "Sauvegarde de la configuration..."
tar czf "$BACKUP_DIR/config/matrix_config_${DATE}.tar.gz" \
    -C "$MATRIX_PATH/inventory" .

# 4. Backup des données Synapse
echo "Sauvegarde des données Synapse..."
tar czf "$BACKUP_DIR/data/matrix_synapse_data_${DATE}.tar.gz" \
    -C /matrix-data/synapse .

# 5. Liste des salons et utilisateurs
echo "Export des métadonnées..."
docker exec matrix-postgres psql -U matrix -d synapse -c "\dt" > "$BACKUP_DIR/metadata_tables_${DATE}.txt"
docker exec matrix-postgres psql -U matrix -d synapse -c "SELECT name, user_id FROM users;" > "$BACKUP_DIR/users_${DATE}.txt"
docker exec matrix-postgres psql -U matrix -d synapse -c "SELECT room_id, name FROM room_stats_state;" > "$BACKUP_DIR/rooms_${DATE}.txt"

# 6. Nettoyage des anciens backups
echo "Nettoyage des backups > $RETENTION_DAYS jours..."
find "$BACKUP_DIR" -type f -name "*.tar.gz" -mtime +$RETENTION_DAYS -delete
find "$BACKUP_DIR" -type f -name "*.sql.gz" -mtime +$RETENTION_DAYS -delete

# Statistiques
BACKUP_SIZE=$(du -sh "$BACKUP_DIR" | cut -f1)
echo -e "${GREEN}[BACKUP] Terminé - Taille totale: $BACKUP_SIZE${NC}"

# Vérification d'intégrité
for file in "$BACKUP_DIR"/postgres/matrix_db_${DATE}.sql.gz \
            "$BACKUP_DIR"/media/matrix_media_${DATE}.tar.gz \
            "$BACKUP_DIR"/config/matrix_config_${DATE}.tar.gz; do
    if [ -f "$file" ]; then
        echo "✓ $(basename $file) - $(du -h $file | cut -f1)"
    else
        echo -e "${RED}✗ $(basename $file) - MANQUANT${NC}"
    fi
done
BACKUP_SCRIPT
    
    chmod +x /usr/local/bin/matrix-backup.sh
    
    # Script de restauration
    cat > /usr/local/bin/matrix-restore.sh << 'RESTORE_SCRIPT'
#!/bin/bash

# Script de restauration Matrix

BACKUP_DIR="/matrix-backups"
MATRIX_PATH="/matrix/matrix-docker-ansible-deploy"

echo "=== Restauration Matrix ==="
echo ""
echo "Backups disponibles:"
echo ""
echo "PostgreSQL:"
ls -lah "$BACKUP_DIR"/postgres/*.sql.gz 2>/dev/null | tail -5
echo ""
echo "Médias:"
ls -lah "$BACKUP_DIR"/media/*.tar.gz 2>/dev/null | tail -5
echo ""

read -p "Date du backup à restaurer (format: YYYYMMDD_HHMMSS): " BACKUP_DATE

if [ -z "$BACKUP_DATE" ]; then
    echo "Date requise!"
    exit 1
fi

echo "ATTENTION: Cette opération va écraser les données actuelles!"
read -p "Êtes-vous sûr? (yes/no): " confirm

if [ "$confirm" != "yes" ]; then
    echo "Annulé"
    exit 0
fi

cd "$MATRIX_PATH"

# Arrêter les services
echo "Arrêt des services..."
ansible-playbook -i inventory/hosts setup.yml --tags=stop

# Restaurer PostgreSQL
if [ -f "$BACKUP_DIR/postgres/matrix_db_${BACKUP_DATE}.sql.gz" ]; then
    echo "Restauration PostgreSQL..."
    gunzip -c "$BACKUP_DIR/postgres/matrix_db_${BACKUP_DATE}.sql.gz" | \
        docker exec -i matrix-postgres psql -U matrix
fi

# Restaurer les médias
if [ -f "$BACKUP_DIR/media/matrix_media_${BACKUP_DATE}.tar.gz" ]; then
    echo "Restauration des médias..."
    rm -rf /matrix-data/media_store/*
    tar xzf "$BACKUP_DIR/media/matrix_media_${BACKUP_DATE}.tar.gz" \
        -C /matrix-data/media_store
fi

# Restaurer la configuration
if [ -f "$BACKUP_DIR/config/matrix_config_${BACKUP_DATE}.tar.gz" ]; then
    echo "Restauration de la configuration..."
    tar xzf "$BACKUP_DIR/config/matrix_config_${BACKUP_DATE}.tar.gz" \
        -C "$MATRIX_PATH/inventory"
fi

# Redémarrer les services
echo "Redémarrage des services..."
ansible-playbook -i inventory/hosts setup.yml --tags=start

echo "Restauration terminée!"
RESTORE_SCRIPT
    
    chmod +x /usr/local/bin/matrix-restore.sh
    
    # Script d'export/import PostgreSQL
    cat > /usr/local/bin/matrix-db-tools.sh << 'DB_TOOLS'
#!/bin/bash

# Outils pour la base de données Matrix

case "$1" in
    export)
        echo "Export de la base de données..."
        OUTPUT_FILE="${2:-matrix_export_$(date +%Y%m%d_%H%M%S).sql}"
        docker exec matrix-postgres pg_dump -U matrix synapse > "$OUTPUT_FILE"
        gzip "$OUTPUT_FILE"
        echo "Export créé: ${OUTPUT_FILE}.gz"
        ;;
        
    import)
        if [ -z "$2" ]; then
            echo "Usage: $0 import <fichier.sql.gz>"
            exit 1
        fi
        echo "Import de la base de données..."
        gunzip -c "$2" | docker exec -i matrix-postgres psql -U matrix synapse
        echo "Import terminé"
        ;;
        
    stats)
        echo "=== Statistiques de la base de données ==="
        docker exec matrix-postgres psql -U matrix synapse -c "
            SELECT 
                pg_database.datname,
                pg_size_pretty(pg_database_size(pg_database.datname)) AS size
            FROM pg_database;"
        
        echo ""
        echo "=== Top 10 des plus grandes tables ==="
        docker exec matrix-postgres psql -U matrix synapse -c "
            SELECT 
                schemaname AS schema,
                tablename AS table,
                pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) AS size
            FROM pg_tables
            WHERE schemaname NOT IN ('pg_catalog', 'information_schema')
            ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC
            LIMIT 10;"
        ;;
        
    vacuum)
        echo "Optimisation de la base de données..."
        docker exec matrix-postgres psql -U matrix synapse -c "VACUUM ANALYZE;"
        echo "Optimisation terminée"
        ;;
        
    compress)
        echo "Compression de l'état des salons..."
        docker exec matrix-synapse /usr/local/bin/synapse_auto_compressor
        echo "Compression terminée"
        ;;
        
    *)
        echo "Usage: $0 {export|import|stats|vacuum|compress}"
        echo ""
        echo "  export [fichier]  - Exporter la base de données"
        echo "  import <fichier>  - Importer une base de données"
        echo "  stats            - Afficher les statistiques"
        echo "  vacuum           - Optimiser la base de données"
        echo "  compress         - Compresser l'état des salons"
        exit 1
        ;;
esac
DB_TOOLS
    
    chmod +x /usr/local/bin/matrix-db-tools.sh
    
    # Crontab pour backup automatique
    (crontab -l 2>/dev/null; echo "$BACKUP_SCHEDULE /usr/local/bin/matrix-backup.sh >> /var/log/matrix-backup.log 2>&1") | crontab -
    
    log_success "Scripts de sauvegarde créés"
}

# =====================================
# DÉPLOIEMENT MATRIX
# =====================================

deploy_matrix() {
    log_section "DÉPLOIEMENT MATRIX"
    
    cd "$MATRIX_PLAYBOOK_PATH"
    
    # Installation des rôles Ansible
    log "Installation des rôles Ansible..."
    ansible-galaxy install -r requirements.yml --force
    
    # Setup initial
    log "Configuration initiale..."
    ansible-playbook -i inventory/hosts setup.yml --tags=setup-all
    
    # Déploiement
    log "Déploiement de Matrix..."
    ansible-playbook -i inventory/hosts setup.yml --tags=install-all,start
    
    log_success "Matrix déployé avec succès!"
}

# =====================================
# CONFIGURATION POST-INSTALLATION
# =====================================

post_install() {
    log_section "CONFIGURATION POST-INSTALLATION"
    
    # Créer l'utilisateur admin
    log "Création de l'utilisateur administrateur..."
    cd "$MATRIX_PLAYBOOK_PATH"
    
    ADMIN_PASSWORD=$(pwgen -s 16 1)
    
    docker exec matrix-synapse register_new_matrix_user \
        -u "$MATRIX_ADMIN_USER" \
        -p "$ADMIN_PASSWORD" \
        -a \
        -c /data/homeserver.yaml \
        http://localhost:8008
    
    # Sauvegarder les credentials
    cat > /root/matrix-credentials.txt << EOF
========================================
MATRIX SERVER CREDENTIALS
========================================
URL: https://$MATRIX_SERVER_NAME
Domain: $MATRIX_DOMAIN

Admin User: @$MATRIX_ADMIN_USER:$MATRIX_DOMAIN
Admin Password: $ADMIN_PASSWORD

Element Web: https://$MATRIX_SERVER_NAME/element

PostgreSQL Password: $POSTGRES_PASSWORD
Redis Password: $REDIS_PASSWORD

Registration Secret: $MATRIX_REGISTRATION_SHARED_SECRET
========================================
EOF
    
    chmod 600 /root/matrix-credentials.txt
    
    # Créer un script de gestion
    cat > /usr/local/bin/matrix-manage.sh << 'MANAGE_SCRIPT'
#!/bin/bash

MATRIX_PATH="/matrix/matrix-docker-ansible-deploy"
cd "$MATRIX_PATH"

case "$1" in
    start)
        ansible-playbook -i inventory/hosts setup.yml --tags=start
        ;;
    stop)
        ansible-playbook -i inventory/hosts setup.yml --tags=stop
        ;;
    restart)
        ansible-playbook -i inventory/hosts setup.yml --tags=stop
        sleep 5
        ansible-playbook -i inventory/hosts setup.yml --tags=start
        ;;
    update)
        git pull
        ansible-playbook -i inventory/hosts setup.yml --tags=setup-all,start
        ;;
    status)
        docker ps | grep matrix
        ;;
    logs)
        docker logs -f --tail=100 matrix-synapse
        ;;
    user-create)
        if [ -z "$2" ]; then
            echo "Usage: $0 user-create <username>"
            exit 1
        fi
        docker exec -it matrix-synapse register_new_matrix_user \
            -c /data/homeserver.yaml \
            http://localhost:8008
        ;;
    user-admin)
        if [ -z "$2" ]; then
            echo "Usage: $0 user-admin <username>"
            exit 1
        fi
        docker exec matrix-postgres psql -U matrix synapse -c \
            "UPDATE users SET admin = 1 WHERE name = '@$2:$MATRIX_DOMAIN';"
        ;;
    room-list)
        docker exec matrix-postgres psql -U matrix synapse -c \
            "SELECT room_id, name, topic FROM room_stats_state ORDER BY current_state_events DESC LIMIT 20;"
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|update|status|logs|user-create|user-admin|room-list}"
        exit 1
        ;;
esac
MANAGE_SCRIPT
    
    chmod +x /usr/local/bin/matrix-manage.sh
    
    log_success "Configuration post-installation terminée"
}

# =====================================
# FIREWALL ET SÉCURITÉ
# =====================================

configure_security() {
    log_section "CONFIGURATION SÉCURITÉ"
    
    # UFW
    ufw allow 22/tcp comment 'SSH'
    ufw allow 80/tcp comment 'HTTP'
    ufw allow 443/tcp comment 'HTTPS'
    ufw allow 8448/tcp comment 'Matrix Federation'
    ufw allow 3478/tcp comment 'TURN'
    ufw allow 3478/udp comment 'TURN'
    ufw allow 49152:49172/udp comment 'TURN UDP'
    ufw --force enable
    
    # Fail2ban pour Matrix
    cat > /etc/fail2ban/jail.d/matrix.conf << 'EOF'
[matrix-synapse]
enabled = true
filter = matrix-synapse
port = http,https
logpath = /matrix-data/synapse/homeserver.log
maxretry = 5
findtime = 600
bantime = 3600

[matrix-nginx]
enabled = true
filter = nginx-http-auth
port = http,https
logpath = /matrix-data/nginx/access.log
maxretry = 5
findtime = 600
bantime = 3600
EOF
    
    # Filtre Fail2ban pour Matrix
    cat > /etc/fail2ban/filter.d/matrix-synapse.conf << 'EOF'
[Definition]
failregex = ^.*Failed password for user .* from <HOST>.*$
            ^.*Invalid username or password.*from <HOST>.*$
ignoreregex =
EOF
    
    systemctl restart fail2ban
    
    log_success "Sécurité configurée"
}

# =====================================
# RAPPORT FINAL
# =====================================

generate_report() {
    log_section "GÉNÉRATION DU RAPPORT"
    
    cat > /root/matrix-deployment-report.txt << EOF
========================================
RAPPORT DE DÉPLOIEMENT MATRIX
========================================
Date: $(date)
========================================

CONFIGURATION:
- Domaine: $MATRIX_DOMAIN
- Serveur: $MATRIX_SERVER_NAME
- Admin: @$MATRIX_ADMIN_USER:$MATRIX_DOMAIN

URLS:
- Element Web: https://$MATRIX_SERVER_NAME/element
- Synapse: https://$MATRIX_SERVER_NAME
- Federation: https://$MATRIX_SERVER_NAME:8448

SERVICES DÉPLOYÉS:
$(docker ps --format "table {{.Names}}\t{{.Status}}" | grep matrix)

COMMANDES UTILES:
- matrix-manage.sh : Gestion du serveur
- matrix-backup.sh : Sauvegarde manuelle
- matrix-restore.sh : Restauration
- matrix-db-tools.sh : Outils base de données

SAUVEGARDES:
- Automatiques: $BACKUP_SCHEDULE
- Rétention: $BACKUP_RETENTION_DAYS jours
- Chemin: $BACKUP_PATH

PROCHAINES ÉTAPES:
1. Éditer vars.yml pour activer les modules souhaités
2. Configurer OIDC si nécessaire
3. Activer les bridges souhaités
4. Tester les sauvegardes
5. Configurer le monitoring

FICHIERS IMPORTANTS:
- Configuration: $MATRIX_PLAYBOOK_PATH/inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml
- Credentials: /root/matrix-credentials.txt
- Logs: /matrix-data/synapse/homeserver.log

========================================
DÉPLOIEMENT TERMINÉ AVEC SUCCÈS
========================================
EOF
    
    cat /root/matrix-deployment-report.txt
}

# =====================================
# FONCTION PRINCIPALE
# =====================================

main() {
    echo -e "${MAGENTA}"
    echo "╔══════════════════════════════════════════════════╗"
    echo "║          DÉPLOIEMENT MATRIX SYNAPSE              ║"
    echo "║     Basé sur matrix-docker-ansible-deploy        ║"
    echo "╚══════════════════════════════════════════════════╝"
    echo -e "${NC}"
    
    check_root
    configure_matrix
    install_prerequisites
    download_playbook
    generate_inventory
    generate_vars
    create_backup_scripts
    deploy_matrix
    post_install
    configure_security
    generate_report
    
    echo ""
    echo -e "${GREEN}Déploiement terminé!${NC}"
    echo -e "${YELLOW}Consultez /root/matrix-credentials.txt pour les identifiants${NC}"
    echo -e "${CYAN}Éditez vars.yml pour activer d'autres modules${NC}"
}

# Exécution
main "$@"