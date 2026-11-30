#!/usr/bin/env bash
# Maintainer helper: copy the deployment kit into keycloak/kit/ before building the image.
set -e; cd "$(dirname "$0")"
rm -rf keycloak/kit && mkdir -p keycloak/kit
cp -r docker-compose.yml Caddyfile .env.example install.sh manage.sh README.md LICENSE docs keycloak/kit/
echo "keycloak/kit/ updated"
