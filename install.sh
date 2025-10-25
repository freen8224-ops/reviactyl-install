#!/bin/bash
# NOVA Auto Installer - Reviactyl / Pterodactyl / Wings / Cloudflared / Tailscale / Neofetch
# Put this file in your GitHub repo and run via:
# bash <(curl -s https://raw.githubusercontent.com/<USER>/reviactyl-install/main/install.sh)

LOG="/root/nova_installer.log"
exec > >(tee -a "$LOG") 2>&1

# ---------- CONFIG (edit if you want non-interactive behavior) ----------
# TAILSCALE_AUTHKEY: if you want Tailscale to auto-up, set your auth key here.
TAIlSCALE_AUTHKEY=""      # e.g. "tskey-auth-xxxxxx" - leave empty to require manual 'tailscale up'

# Database / panel placeholders for Pterodactyl/Reviactyl - script will prompt if empty
DB_NAME="reviactyl"
DB_USER="revia_user"
DB_PASS="ChangeMeStrongPassword!"

# Domain placeholders
PANEL_DOMAIN="panel.example.com"

# ---------- Helpers ----------
die() { echo -e "\e[1;31m[FATAL]\e[0m $*"; exit 1; }
info() { echo -e "\e[1;36m[INFO]\e[0m $*"; }
step() { echo -e "\n\e[1;33m==> $*\e[0m"; }

# Basic check: must run as root or via sudo
if [ "$EUID" -ne 0 ]; then
  die "Please run as root (sudo)."
fi

# Detect OS (Ubuntu / Debian)
OS=""
if [ -f /etc/os-release ]; then
  . /etc/os-release
  case "$ID" in
    ubuntu) OS="ubuntu" ;;
    debian) OS="debian" ;;
    *) OS="$ID" ;;
  esac
fi
info "Detected OS: $OS"

# Rainbow banner
echo -e "\n\e[31mN\e[33mO\e[32mV\e[34mA \e[35mA\e[36;1mu\e[31mt\e[33mo\e[32m-\e[34mI\e[35mn\e[36sstaller\e[0m 🌈"
echo -e "\e[1;37mNOVA Auto Installer — logs: $LOG\e[0m"
echo

# ---------- Functions for installs ----------
install_common_packages() {
  step "Updating packages and installing common prerequisites"
  apt-get update -y
  apt-get install -y curl sudo gnupg lsb-release ca-certificates apt-transport-https software-properties-common unzip tar git wget
}

install_cloudflared() {
  step "Installing cloudflared (Cloudflare Tunnel)"
  # Official cloudflared Debian/Ubuntu install
  wget -q -O /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg https://pkg.cloudflare.com/cloudflare-main.gpg
  echo "deb [signed-by=/usr/share/keyrings/cloudflare-warp-archive-keyring.gpg] https://pkg.cloudflare.com/ $(lsb_release -cs) main" \
    > /etc/apt/sources.list.d/cloudflare-client.list
  apt-get update -y
  apt-get install -y cloudflared || {
    info "cloudflared install failed via apt — trying manual..."
    LATEST_DEB="$(curl -s https://api.github.com/repos/cloudflare/cloudflared/releases/latest | grep browser_download_url | grep linux-amd64.deb | cut -d '\"' -f4)"
    wget -O /tmp/cloudflared.deb "$LATEST_DEB"
    dpkg -i /tmp/cloudflared.deb || apt-get -f install -y
  }
  info "cloudflared installed. Use 'cloudflared tunnel' to configure."
}

install_neofetch() {
  step "Installing neofetch"
  apt-get update -y
  apt-get install -y neofetch
  # auto-run neofetch in .bashrc for root & ubuntu user if exists
  if ! grep -q "neofetch" /root/.bashrc 2>/dev/null; then
    echo -e "\n# run neofetch on login\nif [ -x \$(command -v neofetch) ]; then neofetch; fi" >> /root/.bashrc
  fi
  if id ubuntu &>/dev/null && ! grep -q "neofetch" /home/ubuntu/.bashrc 2>/dev/null; then
    echo -e "\n# run neofetch on login\nif [ -x \$(command -v neofetch) ]; then neofetch; fi" >> /home/ubuntu/.bashrc
    chown ubuntu:ubuntu /home/ubuntu/.bashrc
  fi
  info "neofetch installed and set to run on login."
}

install_tailscale() {
  step "Installing Tailscale"
  curl -fsSL https://tailscale.com/install.sh | bash
  systemctl enable --now tailscaled || true
  if [ -n "$TAIlSCALE_AUTHKEY" ]; then
    info "Bringing Tailscale up with provided auth key (this will register the node)."
    tailscale up --authkey="$TAIlSCALE_AUTHKEY" || info "tailscale up failed; you may run 'tailscale up' manually."
  else
    info "No Tailscale auth key set. Run 'tailscale up' manually to authenticate this node."
  fi
  info "Tailscale installation complete."
}

install_reviactyl_panel() {
  step "Installing/Replacing Reviactyl panel files (as provided commands)"
  mkdir -p /var/www/pterodactyl
  cd /var/www/pterodactyl || die "Cannot cd to /var/www/pterodactyl"
  rm -rf *
  info "Downloading latest Reviactyl panel archive..."
  curl -Lo panel.tar.gz https://github.com/reviactyl/panel/releases/latest/download/panel.tar.gz
  tar -xzvf panel.tar.gz
  chmod -R 755 storage/* bootstrap/cache/ || true
  info "Installing composer dependencies (may take time)..."
  if ! command -v composer >/dev/null 2>&1; then
    # install composer if missing
    curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer
  fi
  COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader || info "composer install returned non-zero"
  info "Running migrations (ensure DB config in .env is correct)"
  php artisan migrate --seed --force || info "artisan migrate may have failed - check DB connectivity and .env"
  chown -R www-data:www-data /var/www/pterodactyl/*
  info "Reviactyl panel files installed and ownership set."
  systemctl restart pteroq.service 2>/dev/null || info "pteroq restart attempted (may not be present / configured)."
}

install_pterodactyl_panel() {
  step "Installing Pterodactyl Panel (basic automated flow)"
  # Install PHP, nginx, MariaDB, composer, etc. (non-interactive)
  apt-get update -y
  apt-get install -y nginx mariadb-server redis-server git curl unzip tar zip \
    php-fpm php-cli php-mbstring php-xml php-bcmath php-json php-curl php-zip php-gd php-mysql \
    php-pear php-dev build-essential
  # Install Composer if missing
  if ! command -v composer >/dev/null 2>&1; then
    curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer
  fi

  # Create web root & download latest Pterodactyl panel (official)
  mkdir -p /var/www/pterodactyl
  cd /var/www/pterodactyl || die "Cannot cd to /var/www/pterodactyl"
  rm -rf *
  info "Downloading latest pterodactyl panel..."
  curl -Lo panel.tar.gz https://github.com/pterodactyl/panel/releases/latest/download/panel.tar.gz
  tar -xzvf panel.tar.gz
  chmod -R 755 storage/* bootstrap/cache/ || true

  info "Composer install for Pterodactyl (may take several minutes)..."
  COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader || info "composer failed"

  # Basic DB setup prompt
  read -rp "Enter DB root password to create DB/user (leave blank to skip DB creation): " DBROOTPASS
  if [ -n "$DBROOTPASS" ]; then
    mysql -uroot -p"$DBROOTPASS" -e "CREATE DATABASE IF NOT EXISTS pterodactyl; CREATE USER IF NOT EXISTS 'ptero'@'127.0.0.1' IDENTIFIED BY 'ptero_password'; GRANT ALL PRIVILEGES ON pterodactyl.* TO 'ptero'@'127.0.0.1'; FLUSH PRIVILEGES;" || info "DB commands may have failed"
  else
    info "Skipping DB auto-creation. Ensure your .env is set up."
  fi

  php artisan key:generate --force || true
  php artisan migrate --seed --force || info "migration may have issues - check .env"
  chown -R www-data:www-data /var/www/pterodactyl/*
  info "Pterodactyl panel installed. You still need to configure webserver (nginx) and the panel .env file."
}

install_wings() {
  step "Installing Pterodactyl Wings (node agent)"
  # Docker install
  apt-get update -y
  apt-get install -y docker.io curl tar
  systemctl enable --now docker || info "docker enable/start attempted"
  # Download latest wings binary & set up service (official recommended approach)
  mkdir -p /etc/pterodactyl
  cd /etc/pterodactyl || true
  # Grab latest wings binary from GitHub releases
  WINGS_LATEST_URL=$(curl -s https://api.github.com/repos/pterodactyl/wings/releases/latest | grep browser_download_url | grep linux_amd64 | cut -d '"' -f4)
  if [ -n "$WINGS_LATEST_URL" ]; then
    curl -Lo /usr/local/bin/wings "$WINGS_LATEST_URL"
    chmod +x /usr/local/bin/wings
  else
    info "Could not find wings binary URL automatically. Please install wings manually from https://github.com/pterodactyl/wings"
  fi

  # systemd service
  cat > /etc/systemd/system/wings.service <<'EOF'
[Unit]
Description=Pterodactyl Wings
After=docker.service
Requires=docker.service

[Service]
User=root
WorkingDirectory=/etc/pterodactyl
ExecStart=/usr/local/bin/wings
Restart=on-failure
LimitNOFILE=4096

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable --now wings || info "wings service start attempted; check /var/log/syslog for errors"
  info "Wings install step finished. You need to configure /etc/pterodactyl/config.yml with your panel settings."
}

# ---------- Menu ----------
menu() {
  echo
  echo "🌈 NOVA AUTO INSTALLER MENU"
  echo "---------------------------"
  echo "[1] Install Cloudflared (Cloudflare Tunnel)"
  echo "[2] Install Reviactyl Panel (your provided commands)"
  echo "[3] Install Pterodactyl Panel (full panel install)"
  echo "[4] Install Pterodactyl Wings (node)"
  echo "[5] Install Neofetch (auto-run on login)"
  echo "[6] Install Tailscale (auto up if auth key configured)"
  echo "[7] INSTALL ALL (1->6)"
  echo "[0] Exit"
  echo "---------------------------"
  read -rp "Enter choice: " CH
  case "$CH" in
    1) install_common_packages; install_cloudflared ;;
    2) install_common_packages; install_reviactyl_panel ;;
    3) install_common_packages; install_pterodactyl_panel ;;
    4) install_common_packages; install_wings ;;
    5) install_common_packages; install_neofetch ;;
    6) install_common_packages; install_tailscale ;;
    7)
       install_common_packages
       install_cloudflared
       install_reviactyl_panel
       install_pterodactyl_panel
       install_wings
       install_neofetch
       install_tailscale
       ;;
    0) echo "Bye."; exit 0 ;;
    *) echo "Invalid choice"; menu ;;
  esac
}

# If script was called with an argument 'all', run all automatically
if [ "$1" = "all" ]; then
  info "Running full 'all' installation (non-interactive). Edit config at top if needed."
  install_common_packages
  install_cloudflared
  install_reviactyl_panel
  install_pterodactyl_panel
  install_wings
  install_neofetch
  install_tailscale
  info "All tasks attempted. Check $LOG for details."
  exit 0
fi

menu
info "Script finished. Check $LOG for full output."
