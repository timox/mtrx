#!/bin/bash

# =====================================================
# SCRIPT DE MIGRATION MATRIX VERS NOUVEAU SERVEUR
# =====================================================
# Migre un serveur Matrix existant vers ce nouveau déploiement
# Supporte : Synapse, PostgreSQL, médias, configuration
# =====================================================

set -e

# Configuration
SOURCE_SERVER=""
SOURCE_SSH_PORT="22"
SOURCE_SSH_USER="root"
SOURCE_MATRIX_PATH="/matrix"
SOURCE_DATA_PATH="/matrix-data"
SOURCE_DB_NAME="synapse"
SOURCE_DB_USER="synapse"
SOURCE_DB_PASS=""

TARGET_MATRIX_PATH="/matrix/matrix-docker-ansible-deploy"
TARGET_DATA_PATH="/matrix-data"
MIGRATION_DIR="/tmp/matrix-migration"
BACKUP_BEFORE_MIGRATION=true

# Couleurs
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Logging
log() { echo -e "${BLUE}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }

# =====================================
# VÉRIFICATIONS PRÉLIMINAIRES
# =====================================

check_requirements() {
    echo -e "${CYAN}=== Vérification des prérequis ===${NC}"
    
    # Vérifier root
    if [ "$EUID" -ne 0 ]; then
        log_error "Ce script doit être exécuté en root"
    fi
    
    # Vérifier les outils nécessaires
    for tool in rsync ssh pg_dump psql docker ansible-playbook; do
        if ! command -v $tool &> /dev/null; then
            log_error "$tool n'est pas installé"
        fi
    done
    
    # Vérifier que le nouveau serveur est configuré
    if [ ! -d "$TARGET_MATRIX_PATH" ]; then
        log_error "Le nouveau serveur Matrix n'est pas installé. Lancez d'abord deploy-matrix-server.sh"
    fi
    
    log_success "Prérequis vérifiés"
}

# =====================================
# CONFIGURATION INTERACTIVE
# =====================================

configure_migration() {
    echo -e "${CYAN}=== Configuration de la migration ===${NC}"
    echo ""
    
    # Serveur source
    read -p "Serveur source (IP ou hostname): " SOURCE_SERVER
    read -p "Port SSH du serveur source (défaut: 22): " SOURCE_SSH_PORT
    SOURCE_SSH_PORT=${SOURCE_SSH_PORT:-22}
    read -p "Utilisateur SSH (défaut: root): " SOURCE_SSH_USER
    SOURCE_SSH_USER=${SOURCE_SSH_USER:-root}
    
    # Chemins source
    read -p "Chemin Matrix sur le serveur source (défaut: /matrix): " SOURCE_MATRIX_PATH
    SOURCE_MATRIX_PATH=${SOURCE_MATRIX_PATH:-/matrix}
    read -p "Chemin data sur le serveur source (défaut: /matrix-data): " SOURCE_DATA_PATH
    SOURCE_DATA_PATH=${SOURCE_DATA_PATH:-/matrix-data}
    
    # Base de données source
    read -p "Nom de la base de données source (défaut: synapse): " SOURCE_DB_NAME
    SOURCE_DB_NAME=${SOURCE_DB_NAME:-synapse}
    read -p "Utilisateur DB source (défaut: synapse): " SOURCE_DB_USER
    SOURCE_DB_USER=${SOURCE_DB_USER:-synapse}
    read -sp "Mot de passe DB source: " SOURCE_DB_PASS
    echo ""
    
    # Options de migration
    read -p "Effectuer un backup avant migration? (Y/n): " backup_choice
    BACKUP_BEFORE_MIGRATION=${backup_choice:-Y}
    
    # Confirmation
    echo ""
    echo -e "${YELLOW}=== Résumé de la migration ===${NC}"
    echo "Source: $SOURCE_SSH_USER@$SOURCE_SERVER:$SOURCE_SSH_PORT"
    echo "Chemins source: $SOURCE_MATRIX_PATH, $SOURCE_DATA_PATH"
    echo "Base de données: $SOURCE_DB_NAME"
    echo "Backup avant migration: $BACKUP_BEFORE_MIGRATION"
    echo ""
    read -p "Confirmer? (y/N): " -n 1 -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_error "Migration annulée"
    fi
}

# =====================================
# TEST DE CONNEXION
# =====================================

test_connection() {
    echo -e "${CYAN}=== Test de connexion au serveur source ===${NC}"
    
    if ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" "echo 'Connexion OK'" &> /dev/null; then
        log_success "Connexion SSH établie"
    else
        log_error "Impossible de se connecter au serveur source"
    fi
    
    # Vérifier les chemins sur le serveur source
    if ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" "[ -d $SOURCE_DATA_PATH ]"; then
        log_success "Répertoire data trouvé sur le serveur source"
    else
        log_error "Répertoire $SOURCE_DATA_PATH non trouvé sur le serveur source"
    fi
}

# =====================================
# ANALYSE DU SERVEUR SOURCE
# =====================================

analyze_source() {
    echo -e "${CYAN}=== Analyse du serveur source ===${NC}"
    
    # Obtenir la taille des données
    log "Calcul de la taille des données à migrer..."
    
    MEDIA_SIZE=$(ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" \
        "du -sh $SOURCE_DATA_PATH/media_store 2>/dev/null | cut -f1" || echo "0")
    
    DB_SIZE=$(ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" \
        "docker exec matrix-postgres psql -U $SOURCE_DB_USER -d $SOURCE_DB_NAME -t -c \"SELECT pg_size_pretty(pg_database_size('$SOURCE_DB_NAME'));\" 2>/dev/null" || echo "0")
    
    echo "Taille des médias: $MEDIA_SIZE"
    echo "Taille de la base de données: $DB_SIZE"
    
    # Obtenir les statistiques
    log "Récupération des statistiques..."
    
    USER_COUNT=$(ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" \
        "docker exec matrix-postgres psql -U $SOURCE_DB_USER -d $SOURCE_DB_NAME -t -c \"SELECT COUNT(*) FROM users;\" 2>/dev/null" || echo "0")
    
    ROOM_COUNT=$(ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" \
        "docker exec matrix-postgres psql -U $SOURCE_DB_USER -d $SOURCE_DB_NAME -t -c \"SELECT COUNT(*) FROM rooms;\" 2>/dev/null" || echo "0")
    
    echo "Nombre d'utilisateurs: $USER_COUNT"
    echo "Nombre de salons: $ROOM_COUNT"
    
    # Vérifier l'espace disque disponible
    AVAILABLE_SPACE=$(df -h /matrix-data | tail -1 | awk '{print $4}')
    echo "Espace disponible sur ce serveur: $AVAILABLE_SPACE"
    
    echo ""
    read -p "Continuer avec la migration? (y/N): " -n 1 -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_error "Migration annulée"
    fi
}

# =====================================
# BACKUP DU NOUVEAU SERVEUR
# =====================================

backup_target() {
    if [[ "$BACKUP_BEFORE_MIGRATION" =~ ^[Yy]$ ]]; then
        echo -e "${CYAN}=== Backup du serveur actuel ===${NC}"
        
        log "Création d'un backup de sécurité..."
        /usr/local/bin/matrix-backup.sh
        
        log_success "Backup créé dans /matrix-backups"
    fi
}

# =====================================
# ARRÊT DES SERVICES
# =====================================

stop_services() {
    echo -e "${CYAN}=== Arrêt des services ===${NC}"
    
    # Arrêter le serveur source
    log "Arrêt du serveur source..."
    ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" \
        "cd $SOURCE_MATRIX_PATH && docker-compose stop || ansible-playbook -i inventory/hosts setup.yml --tags=stop 2>/dev/null || true"
    
    # Arrêter le serveur cible
    log "Arrêt du serveur cible..."
    cd "$TARGET_MATRIX_PATH"
    ansible-playbook -i inventory/hosts setup.yml --tags=stop
    
    log_success "Services arrêtés"
}

# =====================================
# MIGRATION DE LA BASE DE DONNÉES
# =====================================

migrate_database() {
    echo -e "${CYAN}=== Migration de la base de données ===${NC}"
    
    mkdir -p "$MIGRATION_DIR"
    
    # Export depuis le serveur source
    log "Export de la base de données source..."
    ssh -p "$SOURCE_SSH_PORT" "$SOURCE_SSH_USER@$SOURCE_SERVER" \
        "docker exec matrix-postgres pg_dump -U $SOURCE_DB_USER -d $SOURCE_DB_NAME" | \
        gzip > "$MIGRATION_DIR/source_db.sql.gz"
    
    DB_FILE_SIZE=$(du -h "$MIGRATION_DIR/source_db.sql.gz" | cut -f1)
    log "Base de données exportée: $DB_FILE_SIZE"
    
    # Import dans le nouveau serveur
    log "Import dans la nouvelle base de données..."
    
    # Nettoyer la base cible
    docker exec matrix-postgres psql -U matrix -c "DROP DATABASE IF EXISTS synapse;"
    docker exec matrix-postgres psql -U matrix -c "CREATE DATABASE synapse;"
    
    # Importer les données
    gunzip -c "$MIGRATION_DIR/source_db.sql.gz" | \
        docker exec -i matrix-postgres psql -U matrix -d synapse
    
    log_success "Base de données migrée"
}

# =====================================
# MIGRATION DES MÉDIAS
# =====================================

migrate_media() {
    echo -e "${CYAN}=== Migration des médias ===${NC}"
    
    log "Synchronisation des fichiers médias..."
    log_warning "Cette opération peut prendre du temps selon la taille des médias"
    
    # Créer le répertoire si nécessaire
    mkdir -p "$TARGET_DATA_PATH/media_store"
    
    # Rsync depuis le serveur source
    rsync -avz --progress \
        -e "ssh -p $SOURCE_SSH_PORT" \
        "$SOURCE_SSH_USER@$SOURCE_SERVER:$SOURCE_DATA_PATH/media_store/" \
        "$TARGET_DATA_PATH/media_store/"
    
    # Fixer les permissions
    chown -R 991:991 "$TARGET_DATA_PATH/media_store"
    
    log_success "Médias migrés"
}

# =====================================
# MIGRATION DE LA CONFIGURATION
# =====================================

migrate_config() {
    echo -e "${CYAN}=== Migration de la configuration ===${NC}"
    
    # Récupérer certains fichiers de configuration importants
    log "Récupération de la configuration..."
    
    # homeserver.yaml
    scp -P "$SOURCE_SSH_PORT" \
        "$SOURCE_SSH_USER@$SOURCE_SERVER:$SOURCE_DATA_PATH/synapse/homeserver.yaml" \
        "$MIGRATION_DIR/homeserver.yaml.source" 2>/dev/null || true
    
    # signing keys
    log "Récupération des clés de signature..."
    rsync -avz \
        -e "ssh -p $SOURCE_SSH_PORT" \
        "$SOURCE_SSH_USER@$SOURCE_SERVER:$SOURCE_DATA_PATH/synapse/*.signing.key" \
        "$TARGET_DATA_PATH/synapse/" 2>/dev/null || true
    
    # media repository keys
    rsync -avz \
        -e "ssh -p $SOURCE_SSH_PORT" \
        "$SOURCE_SSH_USER@$SOURCE_SERVER:$SOURCE_DATA_PATH/synapse/*.key" \
        "$TARGET_DATA_PATH/synapse/" 2>/dev/null || true
    
    log_success "Configuration migrée"
    log_warning "Vérifiez vars.yml pour adapter la configuration au nouveau serveur"
}

# =====================================
# MIGRATION DES UTILISATEURS ET SALONS
# =====================================

migrate_users_rooms() {
    echo -e "${CYAN}=== Export des informations utilisateurs/salons ===${NC}"
    
    # Export de la liste des utilisateurs
    log "Export de la liste des utilisateurs..."
    docker exec matrix-postgres psql -U matrix -d synapse -c \
        "SELECT name, admin, deactivated, creation_ts FROM users ORDER BY creation_ts;" \
        > "$MIGRATION_DIR/users_list.txt"
    
    # Export de la liste des salons
    log "Export de la liste des salons..."
    docker exec matrix-postgres psql -U matrix -d synapse -c \
        "SELECT room_id, creator, is_public, room_version FROM rooms ORDER BY room_id;" \
        > "$MIGRATION_DIR/rooms_list.txt"
    
    # Export des alias de salons
    docker exec matrix-postgres psql -U matrix -d synapse -c \
        "SELECT room_alias, room_id FROM room_aliases;" \
        > "$MIGRATION_DIR/room_aliases.txt"
    
    log_success "Informations exportées dans $MIGRATION_DIR"
}

# =====================================
# MISE À JOUR DE LA CONFIGURATION
# =====================================

update_configuration() {
    echo -e "${CYAN}=== Mise à jour de la configuration ===${NC}"
    
    cd "$TARGET_MATRIX_PATH"
    
    # Récupérer le domaine depuis vars.yml
    MATRIX_DOMAIN=$(grep "^matrix_domain:" inventory/host_vars/*/vars.yml | head -1 | awk '{print $2}' | tr -d "'")
    
    log "Domaine Matrix: $MATRIX_DOMAIN"
    
    # Mettre à jour les configurations si nécessaire
    log_warning "Vérifiez et mettez à jour vars.yml avec les paramètres de l'ancien serveur"
    
    # Afficher les paramètres importants à vérifier
    echo ""
    echo "Paramètres à vérifier dans vars.yml:"
    echo "- matrix_synapse_max_upload_size_mb"
    echo "- matrix_synapse_url_preview_enabled"
    echo "- matrix_synapse_enable_registration"
    echo "- matrix_synapse_federation_enabled"
    echo "- Bridges activés"
    echo "- Configuration OIDC/LDAP"
}

# =====================================
# REDÉMARRAGE DES SERVICES
# =====================================

start_services() {
    echo -e "${CYAN}=== Redémarrage des services ===${NC}"
    
    cd "$TARGET_MATRIX_PATH"
    
    # Appliquer la configuration
    log "Application de la configuration..."
    ansible-playbook -i inventory/hosts setup.yml --tags=setup-all
    
    # Démarrer les services
    log "Démarrage des services..."
    ansible-playbook -i inventory/hosts setup.yml --tags=start
    
    # Attendre que les services soient prêts
    sleep 10
    
    # Vérifier l'état
    if docker ps | grep -q matrix-synapse; then
        log_success "Services démarrés"
    else
        log_error "Erreur au démarrage des services"
    fi
}

# =====================================
# VÉRIFICATIONS POST-MIGRATION
# =====================================

verify_migration() {
    echo -e "${CYAN}=== Vérification de la migration ===${NC}"
    
    # Vérifier la base de données
    log "Vérification de la base de données..."
    NEW_USER_COUNT=$(docker exec matrix-postgres psql -U matrix -d synapse -t -c "SELECT COUNT(*) FROM users;" 2>/dev/null)
    NEW_ROOM_COUNT=$(docker exec matrix-postgres psql -U matrix -d synapse -t -c "SELECT COUNT(*) FROM rooms;" 2>/dev/null)
    
    echo "Utilisateurs migrés: $NEW_USER_COUNT"
    echo "Salons migrés: $NEW_ROOM_COUNT"
    
    # Vérifier les médias
    log "Vérification des médias..."
    MEDIA_COUNT=$(find "$TARGET_DATA_PATH/media_store" -type f | wc -l)
    echo "Fichiers médias: $MEDIA_COUNT"
    
    # Vérifier l'accès web
    log "Vérification de l'accès web..."
    MATRIX_DOMAIN=$(grep "^matrix_domain:" "$TARGET_MATRIX_PATH"/inventory/host_vars/*/vars.yml | head -1 | awk '{print $2}' | tr -d "'")
    
    if curl -k -f "https://matrix.$MATRIX_DOMAIN/_matrix/client/versions" &> /dev/null; then
        log_success "API Matrix accessible"
    else
        log_warning "API Matrix non accessible - vérifiez la configuration"
    fi
    
    # Test de fédération
    log "Test de fédération..."
    if curl -k -f "https://matrix.$MATRIX_DOMAIN:8448/_matrix/federation/v1/version" &> /dev/null; then
        log_success "Fédération fonctionnelle"
    else
        log_warning "Fédération non accessible - vérifiez le port 8448"
    fi
}

# =====================================
# NETTOYAGE
# =====================================

cleanup() {
    echo -e "${CYAN}=== Nettoyage ===${NC}"
    
    read -p "Supprimer les fichiers temporaires de migration? (y/N): " -n 1 -r
    echo ""
    
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf "$MIGRATION_DIR"
        log_success "Fichiers temporaires supprimés"
    else
        log_warning "Fichiers temporaires conservés dans $MIGRATION_DIR"
    fi
}

# =====================================
# RAPPORT FINAL
# =====================================

generate_report() {
    echo -e "${CYAN}=== Génération du rapport de migration ===${NC}"
    
    REPORT_FILE="/root/matrix-migration-report.txt"
    
    cat > "$REPORT_FILE" << EOF
========================================
RAPPORT DE MIGRATION MATRIX
========================================
Date: $(date)
========================================

SOURCE:
- Serveur: $SOURCE_SERVER
- Chemin: $SOURCE_MATRIX_PATH
- Base de données: $SOURCE_DB_NAME

DESTINATION:
- Chemin: $TARGET_MATRIX_PATH
- Domaine: $MATRIX_DOMAIN

STATISTIQUES:
- Utilisateurs migrés: $NEW_USER_COUNT
- Salons migrés: $NEW_ROOM_COUNT
- Fichiers médias: $MEDIA_COUNT

FICHIERS IMPORTANTS:
- Liste utilisateurs: $MIGRATION_DIR/users_list.txt
- Liste salons: $MIGRATION_DIR/rooms_list.txt
- Configuration: $TARGET_MATRIX_PATH/inventory/host_vars/matrix.$MATRIX_DOMAIN/vars.yml

VÉRIFICATIONS POST-MIGRATION:
1. Tester la connexion avec un client Matrix
2. Vérifier l'accès aux anciens salons
3. Tester l'upload de médias
4. Vérifier la fédération
5. Contrôler les logs: docker logs matrix-synapse

COMMANDES UTILES:
- Logs: docker logs -f matrix-synapse
- Backup: /usr/local/bin/matrix-backup.sh
- Gestion: matrix-manage.sh

========================================
MIGRATION TERMINÉE
========================================
EOF
    
    cat "$REPORT_FILE"
    log_success "Rapport sauvegardé dans $REPORT_FILE"
}

# =====================================
# FONCTION PRINCIPALE
# =====================================

main() {
    echo -e "${CYAN}"
    echo "╔══════════════════════════════════════════════════╗"
    echo "║            MIGRATION MATRIX SERVER               ║"
    echo "║         Depuis un serveur existant               ║"
    echo "╚══════════════════════════════════════════════════╝"
    echo -e "${NC}"
    
    check_requirements
    configure_migration
    test_connection
    analyze_source
    
    echo ""
    echo -e "${YELLOW}La migration va maintenant commencer.${NC}"
    echo -e "${YELLOW}Les deux serveurs seront arrêtés temporairement.${NC}"
    read -p "Continuer? (y/N): " -n 1 -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_error "Migration annulée"
    fi
    
    backup_target
    stop_services
    migrate_database
    migrate_media
    migrate_config
    migrate_users_rooms
    update_configuration
    start_services
    verify_migration
    cleanup
    generate_report
    
    echo ""
    echo -e "${GREEN}╔══════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║           MIGRATION TERMINÉE AVEC SUCCÈS         ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${YELLOW}Actions recommandées:${NC}"
    echo "1. Testez la connexion avec Element ou un autre client"
    echo "2. Vérifiez l'accès aux anciens salons et messages"
    echo "3. Testez la fédération avec d'autres serveurs"
    echo "4. Mettez à jour le DNS pour pointer vers ce serveur"
    echo "5. Surveillez les logs: docker logs -f matrix-synapse"
}

# Exécution
main "$@"