#!/bin/bash
# =============================================================================
#  lemp_setup_mac.sh
#  Nginx + PHP + MySQL setup script for macOS (Homebrew)
#  Equivalent of lemp_setup.sh (WSL / Ubuntu) for Mac.
#
#  Usage:  bash lemp_setup_mac.sh      (do NOT run with sudo)
# =============================================================================

set -euo pipefail

# Console color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# Helper functions (defined first so they can be used anywhere below)
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }
section() { echo -e "\n${BOLD}${CYAN}=== $* ===${NC}"; }

# Environment variables
MYSQL_ROOT_PASSWORD="password"
DB_NAME="testdb"            # MySQL test database name
DB_USER="testuser"          # MySQL test user name
DB_PASSWORD="testpassword"  # Password for the MySQL test user
HTTP_PORT="8080"            # Port 80 needs root on macOS, so 8080 is used
WEB_ROOT="${HOME}/lemp/www" # Document root (owned by the current user)

# Homebrew formulae
#   PHP 8.3   : same version as the Ubuntu 24.04 script
#   MySQL 8.4 : LTS release (Ubuntu 24.04 ships 8.0; 8.0 is EOL on Homebrew)
PHP_FORMULA="php@8.3"
MYSQL_FORMULA="mysql@8.4"
NGINX_FORMULA="nginx"

# Filled in after Homebrew is detected
BREW_PREFIX=""
PHP_PREFIX=""
MYSQL_PREFIX=""
PHP_VERSION=""
MYSQL=""

# Non-root execution check (Homebrew must not be run as root)
check_not_root() {
    if [[ $EUID -eq 0 ]]; then
        error "Do not run this script with sudo. Homebrew refuses to run as root.\n ex) bash $0"
    fi
}

# Check macOS and Homebrew
check_macos() {
    if [[ "$(uname -s)" != "Darwin" ]]; then
        error "This script is for macOS. Detected: $(uname -s)"
    fi
    info "Detected macOS $(sw_vers -productVersion) ($(uname -m))."

    if ! command -v brew >/dev/null 2>&1; then
        error "Homebrew not found. Install it from https://brew.sh first."
    fi
    BREW_PREFIX="$(brew --prefix)"
    info "Homebrew prefix: ${BREW_PREFIX}"
}

# Package update
update_packages() {
    section "Updating Homebrew."
    brew update
    success "Homebrew updated successfully."
}

# Nginx installation
install_nginx() {
    section "Nginx installation"
    brew install "${NGINX_FORMULA}"
    "${BREW_PREFIX}/bin/nginx" -v
    success "Nginx installation completed successfully."
}

# PHP installation
install_php() {
    section "PHP (${PHP_FORMULA}) installation"

    # Homebrew's PHP already includes mysql(PDO), curl and mbstring.
    brew install "${PHP_FORMULA}"

    PHP_PREFIX="$(brew --prefix "${PHP_FORMULA}")"
    PHP_VERSION="$("${PHP_PREFIX}/bin/php" -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"

    "${PHP_PREFIX}/bin/php" -v
    for ext in pdo_mysql mysqli curl mbstring; do
        if "${PHP_PREFIX}/bin/php" -m | grep -qi "^${ext}$"; then
            info "PHP extension '${ext}' is available."
        else
            warn "PHP extension '${ext}' is NOT available."
        fi
    done
    success "PHP ${PHP_VERSION} installation completed successfully."
}

# Wait until mysqld accepts connections
wait_for_mysql() {
    local i
    for i in $(seq 1 30); do
        if "${MYSQL_PREFIX}/bin/mysqladmin" ping -u root --silent >/dev/null 2>&1 \
           || "${MYSQL_PREFIX}/bin/mysqladmin" ping -u root -p"${MYSQL_ROOT_PASSWORD}" --silent >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done
    error "MySQL did not start within 30 seconds. Check: brew services info ${MYSQL_FORMULA}"
}

# MySQL installation
install_mysql() {
    section "MySQL (${MYSQL_FORMULA}) installation"

    # Homebrew initializes the data directory with an empty root password.
    brew install "${MYSQL_FORMULA}"
    MYSQL_PREFIX="$(brew --prefix "${MYSQL_FORMULA}")"
    MYSQL="${MYSQL_PREFIX}/bin/mysql"

    echo "Try to start service"
    brew services start "${MYSQL_FORMULA}"
    wait_for_mysql
    echo "Service started"

    # Configure root password and authentication method
    if "${MYSQL}" -u root -e "SELECT 1" >/dev/null 2>&1; then
        # First run: root has no password yet
        "${MYSQL}" -u root <<-EOF
        ALTER USER 'root'@'localhost'
            IDENTIFIED WITH caching_sha2_password BY '${MYSQL_ROOT_PASSWORD}';
        FLUSH PRIVILEGES;
EOF
        info "Set MySQL root password."
    elif "${MYSQL}" -u root -p"${MYSQL_ROOT_PASSWORD}" -e "SELECT 1" >/dev/null 2>&1; then
        info "MySQL root password is already set. Skipped."
    else
        error "Cannot log in to MySQL as root (password differs from MYSQL_ROOT_PASSWORD)."
    fi

    "${MYSQL}" --version
    success "MySQL installation completed successfully."
}

# Test MySQL database connection
setup_database() {
    section "Create database and user"

    "${MYSQL}" -u root -p"${MYSQL_ROOT_PASSWORD}" <<-EOF
        CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`
            CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
        CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost'
            IDENTIFIED BY '${DB_PASSWORD}';
        CREATE USER IF NOT EXISTS '${DB_USER}'@'127.0.0.1'
            IDENTIFIED BY '${DB_PASSWORD}';
        GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
        GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'127.0.0.1';
        FLUSH PRIVILEGES;
EOF

    success "Create database \"${DB_NAME}\" and user \"${DB_USER}\"."
}

# Setup web root directory and test scripts
setup_webroot() {
    section "Creating web root directory and test scripts"

    # nginx / php-fpm started by `brew services` run as the current user,
    # so the files just need to be owned by this user.
    mkdir -p "${WEB_ROOT}"
    chmod 755 "${WEB_ROOT}"

    # phpinfo() for test
    cat > "${WEB_ROOT}/index.php" <<'PHPEOF'
<?php
phpinfo();
PHPEOF

    # Test MySQL DB connection.
    cat > "${WEB_ROOT}/db_test.php" <<PHPEOF
<?php
\$host = '127.0.0.1';
\$db   = '${DB_NAME}';
\$user = '${DB_USER}';
\$pass = '${DB_PASSWORD}';

try {
    \$pdo = new PDO("mysql:host=\$host;dbname=\$db;charset=utf8mb4", \$user, \$pass);
    echo '<p style="color:green;font-size:1.5em">Successfully connected to MySQL.</p>';
} catch (PDOException \$e) {
    echo '<p style="color:red;font-size:1.5em">Failed to connect to MySQL: ' . \$e->getMessage() . '</p>';
}
PHPEOF

    chmod 644 "${WEB_ROOT}/index.php" "${WEB_ROOT}/db_test.php"
    success "Made web root directory and test scripts for 「${WEB_ROOT}」."
}

# Configure Nginx virtual host settings
configure_nginx() {
    section "Nginx virtual host settings"

    local NGINX_DIR="${BREW_PREFIX}/etc/nginx"
    local NGINX_CONF="${NGINX_DIR}/nginx.conf"
    local VHOST_FILE="${NGINX_DIR}/servers/lemp.conf"

    mkdir -p "${NGINX_DIR}/servers"

    # Back up the original nginx.conf once (it contains a default server on 8080)
    if [[ ! -f "${NGINX_CONF}.orig" ]]; then
        cp "${NGINX_CONF}" "${NGINX_CONF}.orig"
        info "Backed up original config to ${NGINX_CONF}.orig"
    fi

    # Minimal main config that only loads servers/*.conf
    cat > "${NGINX_CONF}" <<'NGINXEOF'
worker_processes  1;

events {
    worker_connections  1024;
}

http {
    include       mime.types;
    default_type  application/octet-stream;
    sendfile      on;
    keepalive_timeout  65;

    include servers/*.conf;
}
NGINXEOF

    # Virtual host (PHP-FPM on Homebrew listens on 127.0.0.1:9000)
    cat > "${VHOST_FILE}" <<NGINXEOF
server {
    listen ${HTTP_PORT};
    server_name localhost;
    root ${WEB_ROOT};
    index index.php index.html index.htm;

    charset utf-8;
    client_max_body_size 50M;

    location ~ \.php\$ {
        if (!-f \$document_root\$fastcgi_script_name) {
            return 404;
        }
        fastcgi_pass            127.0.0.1:9000;
        fastcgi_index           index.php;
        fastcgi_param           SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        include                 fastcgi_params;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}
NGINXEOF

    # test
    "${BREW_PREFIX}/bin/nginx" -t
    brew services restart "${NGINX_FORMULA}"

    success "Nginx virtual host setting completed."
}

# Configure PHP-FPM settings
configure_php_fpm() {
    section "Configure PHP-FPM"

    local PHP_ETC="${BREW_PREFIX}/etc/php/${PHP_VERSION}"
    local PHP_INI="${PHP_ETC}/php.ini"
    local FPM_POOL="${PHP_ETC}/php-fpm.d/www.conf"

    [[ -f "${PHP_INI}" ]] || error "php.ini not found: ${PHP_INI}"

    # Apply recommended settings (BSD sed: -i needs a suffix argument)
    sed -i '' 's/^upload_max_filesize.*/upload_max_filesize = 50M/'   "${PHP_INI}"
    sed -i '' 's/^post_max_size.*/post_max_size = 50M/'               "${PHP_INI}"
    sed -i '' 's/^memory_limit.*/memory_limit = 256M/'                "${PHP_INI}"
    sed -i '' 's/^max_execution_time.*/max_execution_time = 300/'     "${PHP_INI}"
    sed -i '' 's/^;*date.timezone.*/date.timezone = Asia\/Tokyo/'     "${PHP_INI}"

    # Make sure PHP-FPM listens where nginx expects it
    if [[ -f "${FPM_POOL}" ]]; then
        sed -i '' 's|^listen = .*|listen = 127.0.0.1:9000|' "${FPM_POOL}"
    fi

    # Start (or restart to apply php.ini) PHP-FPM
    brew services restart "${PHP_FORMULA}"

    success "Configured PHP-FPM."
}

generate_lemp_start() {
    section "Generate LEMP stack start/stop scripts"

    local AUTOSTART="./lemp_start.sh"
    local AUTOSTOP="./lemp_stop.sh"

    cat > "${AUTOSTART}" <<STARTEOF
#!/bin/bash
# Start LEMP stack services (macOS / Homebrew).
brew services start ${MYSQL_FORMULA}
brew services start ${PHP_FORMULA}
brew services start ${NGINX_FORMULA}
echo "LEMP stack services started."
echo "  http://localhost:${HTTP_PORT}/"
STARTEOF

    cat > "${AUTOSTOP}" <<STOPEOF
#!/bin/bash
# Stop LEMP stack services (macOS / Homebrew).
brew services stop ${NGINX_FORMULA}
brew services stop ${PHP_FORMULA}
brew services stop ${MYSQL_FORMULA}
echo "LEMP stack services stopped."
STOPEOF

    chmod +x "${AUTOSTART}" "${AUTOSTOP}"
    success "Generated 「${AUTOSTART}」 and 「${AUTOSTOP}」."
}

show_summary() {
    section "Done"
    brew services list | grep -E "^(${NGINX_FORMULA}|${PHP_FORMULA}|${MYSQL_FORMULA})[[:space:]]" || true
    cat <<EOF

  phpinfo : http://localhost:${HTTP_PORT}/
  DB test : http://localhost:${HTTP_PORT}/db_test.php
  Web root: ${WEB_ROOT}

  Note: ${PHP_FORMULA} and ${MYSQL_FORMULA} are keg-only.
  To use 'php' and 'mysql' commands in your terminal, add to ~/.zshrc:
    export PATH="${PHP_PREFIX}/bin:${MYSQL_PREFIX}/bin:\$PATH"

  Services registered with 'brew services' start automatically at login.
EOF
}

main() {
    check_not_root
    check_macos
    update_packages
    install_nginx
    install_php
    install_mysql
    setup_database
    setup_webroot
    configure_nginx
    configure_php_fpm
    generate_lemp_start
    show_summary
}

main "$@"
