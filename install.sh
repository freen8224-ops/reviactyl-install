#!/bin/bash
# ===============================================
# 🌈 NOVA Reviactyl Auto Installer by Valayar Hosting
# ===============================================

# Rainbow banner
echo -e "\n\e[31mN\e[33mO\e[32mV\e[34mA \e[35mR\e[36mE\e[31mV\e[33mI\e[32mA\e[34mC\e[35mT\e[36mY\e[31mL\e[0m 🌈"
echo -e "\e[1;37m-----------------------------------------------\e[0m"
echo -e "\e[1;34mStarting Reviactyl Installation...\e[0m\n"

# Step 1: Clean old panel files
echo -e "\e[1;33m[1/7]\e[0m Removing old panel files..."
cd /var/www/pterodactyl || exit
rm -rf *
echo -e "\e[1;32m✔ Old files removed successfully.\e[0m\n"

# Step 2: Download latest Reviactyl panel
echo -e "\e[1;33m[2/7]\e[0m Downloading latest Reviactyl panel..."
curl -Lo panel.tar.gz https://github.com/reviactyl/panel/releases/latest/download/panel.tar.gz
echo -e "\e[1;32m✔ Download completed.\e[0m\n"

# Step 3: Extract files
echo -e "\e[1;33m[3/7]\e[0m Extracting panel files..."
tar -xzvf panel.tar.gz
chmod -R 755 storage/* bootstrap/cache/
echo -e "\e[1;32m✔ Extraction complete.\e[0m\n"

# Step 4: Install PHP dependencies
echo -e "\e[1;33m[4/7]\e[0m Installing Composer dependencies..."
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader
echo -e "\e[1;32m✔ Composer install complete.\e[0m\n"

# Step 5: Run database migrations
echo -e "\e[1;33m[5/7]\e[0m Running migrations..."
php artisan migrate --seed --force
echo -e "\e[1;32m✔ Database migrated successfully.\e[0m\n"

# Step 6: Set file permissions
echo -e "\e[1;33m[6/7]\e[0m Setting permissions..."
chown -R www-data:www-data /var/www/pterodactyl/*
echo -e "\e[1;32m✔ Permissions set.\e[0m\n"

# Step 7: Restart queue worker
echo -e "\e[1;33m[7/7]\e[0m Restarting queue service..."
sudo systemctl restart pteroq.service
echo -e "\e[1;32m✔ pteroq restarted successfully.\e[0m\n"

# Done
echo -e "\e[1;35m✨ Reviactyl installation finished successfully! ✨\e[0m"
echo -e "\e[1;36mVisit your panel to confirm everything is working.\e[0m\n"
echo -e "\e[1;37mBy NOVA | Valayar Hosting 🌈\e[0m"
