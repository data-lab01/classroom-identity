#!/usr/bin/env bash
# =====================================================================
#  Classroom Identity -- everyday administration
#  Packaged by Robert Bakyayita · MIT License
#  Run from the install folder (default /opt/classroom-identity):  sudo ./manage.sh <command>
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"
DC="docker compose"
KEEP_BACKUPS=${KEEP_BACKUPS:-7}

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✔\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✘\033[0m %s\n' "$*"; }
envval() { grep "^$1=" .env 2>/dev/null | cut -d= -f2- || true; }
setenv() { if grep -q "^$1=" .env; then sed -i.bak "s|^$1=.*|$1=$2|" .env && rm -f .env.bak; else echo "$1=$2" >> .env; fi; }
base_url() { echo "https://$(envval KEYCLOAK_HOST)$(envval HTTPS_PORT_SUFFIX)"; }
realm() { local r; r=$(envval REALM); echo "${r:-university}"; }
fetch() {  # path [curl options...] -> stdout, resolving the host to this server
  local path=$1; shift
  local port; port=$(envval HTTPS_PORT); port=${port:-443}
  curl -sk --max-time 15 --resolve "$(envval KEYCLOAK_HOST):$port:127.0.0.1" "$@" "https://$(envval KEYCLOAK_HOST):$port$path"
}
randsecret() { head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 40 || true; }
reapply() { docker exec keycloak /opt/classroom/classroom-setup.sh 2>&1 | grep -E 'classroom-setup' | sed 's/^/  /' || true; }

usage() {
  cat <<EOF
Classroom Identity -- manage.sh

  status                               Is everything running and healthy?
  apply                                Re-apply the settings in .env now (login sources, branding, apps)
  app-config <gitlab|jupyterhub|opencloud>
                                       Connect an application; prints the settings to paste into that app's .env
  app-add <name> <redirect-url> [--public]
                                       Connect ANY other application (Moodle, Nextcloud, WordPress, Grafana...) by
                                       OpenID Connect. Prints and saves its settings to apps/<name>.txt
  app-add-saml <entity-id> <acs-url>   Connect an application that uses SAML
  app-list | app-info <name> | app-remove <name>
  federation-metadata                  Save this service's SAML metadata (to register with your federation / eduGAIN)
  add-users <file> [student|lecturer|staff]
                                       Local accounts (guests, visitors): one "username" or "username, Full Name[, email]"
                                       per line. Saves passwords to logins/<date>.csv and printable slips (.html)
  reset-password <username> | remove-user <username> | list-users
  logs [all]                           Setup messages (or "all" logs, live)
  backup | restore <folder>            Database backup (keeps the last $KEEP_BACKUPS) / restore
  update | stop | start | restart | uninstall [--purge]

Admin console: $(base_url)/admin   (only from ADMIN_ALLOWED_IPS)   user: admin
EOF
}

cmd_status() {
  bold "Classroom Identity status  ($(envval INSTITUTION_NAME))"
  for c in keycloak keycloak-postgres keycloak-caddy; do
    st=$(docker inspect -f '{{.State.Status}}{{if .State.Health}} ({{.State.Health.Status}}){{end}}' "$c" 2>/dev/null || echo missing)
    [[ "$st" == running* && "$st" != *unhealthy* ]] && ok "$c: $st" || bad "$c: $st"
  done
  docker logs keycloak 2>&1 | grep -q 'classroom-setup\] Setup complete' && ok "Configuration applied" || bad "Configuration not applied yet (Keycloak may still be starting)"
  code=$(fetch "/realms/$(realm)/.well-known/openid-configuration" -o /dev/null -w '%{http_code}' || true)
  [ "$code" = 200 ] && ok "Sign-in service answers: $(base_url)/realms/$(realm)" || bad "Sign-in service returned: ${code:-no answer}"
  echo "  Login sources:"
  [ -n "$(envval SAML_IDP_METADATA_URL)" ] && echo "    - SAML federation: $(envval SAML_IDP_METADATA_URL)"
  [ -n "$(envval LDAP_URL)" ] && echo "    - Campus directory: $(envval LDAP_URL)"
  [ -n "$(envval MICROSOFT_CLIENT_ID)" ] && echo "    - Microsoft 365 (tenant $(envval MICROSOFT_TENANT_ID))"
  [ -n "$(envval GOOGLE_CLIENT_ID)" ] && echo "    - Google Workspace ($(envval GOOGLE_HOSTED_DOMAIN))"
  echo "    - Local accounts (guests): always available"
  echo "  Accounts: $(docker exec keycloak /opt/classroom/classroom-users list 2>/dev/null | tail -n +2 | grep -c . || true)"
  echo "  Connected apps: $( for a in GITLAB JUPYTERHUB OPENCLOUD; do [ -n "$(envval ${a}_HOST)" ] && printf '%s ' "$(echo $a | tr A-Z a-z)"; done)"
  last=$(ls -1d backups/20* 2>/dev/null | tail -1 || true); echo "  Last backup: ${last:-none yet -- run ./manage.sh backup}"
}

cmd_app_config() {
  local app=${1:-} host secret
  case "$app" in
    gitlab|jupyterhub) ;; opencloud) ;; *) echo "Usage: ./manage.sh app-config <gitlab|jupyterhub|opencloud>"; exit 1 ;;
  esac
  local KEY; KEY=$(echo "$app" | tr a-z A-Z)
  host=$(envval "${KEY}_HOST")
  if [ -z "$host" ]; then read -r -p "Web address of $app (e.g. $app.umu.ac.ug): " host < /dev/tty; setenv "${KEY}_HOST" "$host"; fi
  if [ "$app" != opencloud ]; then
    secret=$(envval "${KEY}_CLIENT_SECRET"); [ -n "$secret" ] || { secret=$(randsecret); setenv "${KEY}_CLIENT_SECRET" "$secret"; }
  fi
  $DC up -d keycloak >/dev/null 2>&1; sleep 2; reapply
  local pretty; case "$app" in gitlab) pretty=GitLab ;; jupyterhub) pretty=JupyterHub ;; opencloud) pretty=OpenCloud ;; esac
  bold "Paste these lines into the .env of Classroom $pretty ($host), then run its ./manage.sh start:"
  echo "SSO_ISSUER_URL=$(base_url)/realms/$(realm)"
  echo "SSO_CLIENT_ID=$app"
  [ "$app" != opencloud ] && echo "SSO_CLIENT_SECRET=$secret"
  echo "SSO_LABEL=$(envval INSTITUTION_NAME) login"
}

cmd_federation_metadata() {
  [ -n "$(envval SAML_IDP_METADATA_URL)" ] || { echo "Set SAML_IDP_METADATA_URL in .env first (your federation hub or university IdP), then ./manage.sh apply"; exit 1; }
  mkdir -p federation
  fetch "/realms/$(realm)/broker/saml-federation/endpoint/descriptor" > federation/sp-metadata.xml
  grep -q EntityDescriptor federation/sp-metadata.xml || { bad "Could not download the metadata -- is Keycloak running? (./manage.sh status)"; exit 1; }
  ok "Saved federation/sp-metadata.xml"
  cat <<EOF
  Register this service with your national federation (it then becomes available in eduGAIN):
    Entity ID:     $(base_url)/realms/$(realm)
    Metadata URL:  $(base_url)/realms/$(realm)/broker/saml-federation/endpoint/descriptor
    Attributes requested: eduPersonPrincipalName (required), mail, givenName, sn, eduPersonAffiliation
    Suggested entity category: REFEDS Research & Scholarship (R&S)
EOF
}

make_slips() {
  local csvf=$1 html=$2 url; url="$(base_url)/realms/$(realm)/account"
  {
    echo '<!doctype html><html><head><meta charset="utf-8"><title>Logins</title><style>body{font-family:-apple-system,Segoe UI,Roboto,sans-serif;margin:1cm}.grid{display:grid;grid-template-columns:1fr 1fr;gap:.6cm}.slip{border:1px dashed #888;padding:.5cm;break-inside:avoid}.inst{font-size:10pt;color:#666}.name{font-size:14pt;font-weight:600;margin:2px 0 8px}th{text-align:left;padding-right:10px;font-weight:500;color:#444}.mono{font-family:Menlo,Consolas,monospace;font-size:13pt}.note{font-size:8.5pt;color:#555;margin-top:8px}@media print{h1{display:none}}</style></head><body><h1 style="font-size:13pt">University login slips -- print, cut, keep private.</h1><div class="grid">'
    tail -n +2 "$csvf" | while IFS= read -r line; do
      user=$(echo "$line" | awk -F'","' '{gsub(/^"/,"",$1); print $1}'); pw=$(echo "$line" | awk -F'","' '{print $4}')
      name=$(echo "$line" | awk -F'","' '{print $2}'); [ -n "$pw" ] || continue
      printf '<div class="slip"><div class="inst">%s</div><div class="name">%s</div><table><tr><th>Username</th><td class="mono">%s</td></tr><tr><th>Temporary password</th><td class="mono">%s</td></tr></table><div class="note">Sign in to any university service and choose a new password when asked. Account page: %s</div></div>\n' \
        "$(envval INSTITUTION_NAME)" "${name:-$user}" "$user" "$pw" "$url"
    done
    echo '</div></body></html>'
  } > "$html"
}

cmd_add_users() {
  local file=${1:-} role=${2:-student}
  [ -f "$file" ] || { echo "Usage: ./manage.sh add-users <file> [student|lecturer|staff]"; exit 1; }
  [[ "$role" =~ ^(student|lecturer|staff)$ ]] || { echo "Role must be student, lecturer or staff"; exit 1; }
  mkdir -p logins; chmod 700 logins
  local base; base="logins/$(date +%Y-%m-%d_%H%M%S)-$role"
  docker exec -i keycloak /opt/classroom/classroom-users add "$role" < "$file" > "$base.csv"
  make_slips "$base.csv" "$base.html"; chmod 600 "$base.csv" "$base.html"
  ok "$(grep -cE '"(student|lecturer|staff)"$' "$base.csv" || true) account(s) created  (role: $role)"
  echo "  Passwords: $base.csv    Printable slips: $base.html"
  grep -vE '"(student|lecturer|staff)"$' "$base.csv" | tail -n +2 | awk -F'","' '{gsub(/"/,"",$1); gsub(/"/,"",$5); print "  skipped: " $1 " (" $5 ")"}' || true
}

cmd_backup() {
  local dest; dest="backups/$(date +%Y-%m-%d_%H%M)"; mkdir -p "$dest"
  bold "Backing up to $dest"
  docker exec keycloak-postgres pg_dump -U keycloak -d keycloak --clean --if-exists | gzip > "$dest/keycloak.sql.gz"
  cp .env "$dest/env.backup"; chmod -R go-rwx "$dest"
  ok "Saved: $(du -sh "$dest" | cut -f1)"
  ls -1d backups/20* 2>/dev/null | sort | awk -v k="$KEEP_BACKUPS" '{a[NR]=$0} END {for (i=1; i<=NR-k; i++) print a[i]}' | while read -r o; do rm -rf "$o"; done || true
}

cmd_restore() {
  local src=${1:-}; [ -f "$src/keycloak.sql.gz" ] || { echo "Usage: ./manage.sh restore backups/<date>"; exit 1; }
  bold "Restore $src -- this REPLACES all current accounts and settings."
  local a=${CONFIRM:-}; [ -n "$a" ] || read -r -p "Type RESTORE to continue: " a < /dev/tty; [ "$a" = RESTORE ] || { echo "Cancelled."; exit 1; }
  $DC stop keycloak >/dev/null
  gunzip -c "$src/keycloak.sql.gz" | docker exec -i keycloak-postgres psql -q -U keycloak -d keycloak >/dev/null
  $DC start keycloak >/dev/null; ok "Restored. Keycloak is starting. Check with: ./manage.sh status"
}

cmd_app_add() {
  local name=${1:-} redirect=${2:-} flag=${3:-}
  [ -n "$name" ] && [ -n "$redirect" ] || { echo "Usage: ./manage.sh app-add <name> <redirect-url> [--public]"; echo "  e.g. ./manage.sh app-add moodle https://moodle.umu.ac.ug/admin/oauth2callback.php"; exit 1; }
  mkdir -p apps; chmod 700 apps
  if docker exec keycloak /opt/classroom/classroom-apps add "$name" "$redirect" $flag > "apps/$name.txt"; then
    chmod 600 "apps/$name.txt"; ok "Application '$name' connected. Settings (also saved in apps/$name.txt):"; sed 's/^/    /' "apps/$name.txt"
    echo "  Enter these in $name's OpenID Connect / OAuth2 settings -- see docs/ADDING-APPLICATIONS.md"
  else rm -f "apps/$name.txt"; exit 1; fi
}

case "${1:-help}" in
  status) cmd_status ;;
  app-add) cmd_app_add "${2:-}" "${3:-}" "${4:-}" ;;
  app-add-saml) docker exec keycloak /opt/classroom/classroom-apps add-saml "${2:-}" "${3:-}" ;;
  app-list) docker exec keycloak /opt/classroom/classroom-apps list | column -t -s, ;;
  app-info) docker exec keycloak /opt/classroom/classroom-apps info "${2:-}" ;;
  app-remove) docker exec keycloak /opt/classroom/classroom-apps remove "${2:-}" && rm -f "apps/${2:-}.txt" ;;
  apply) $DC up -d >/dev/null 2>&1; reapply ;;
  app-config) cmd_app_config "${2:-}" ;;
  federation-metadata) cmd_federation_metadata ;;
  add-users) cmd_add_users "${2:-}" "${3:-student}" ;;
  reset-password) [ -n "${2:-}" ] || { echo "Usage: ./manage.sh reset-password <username>"; exit 1; }
                  r=$(docker exec keycloak /opt/classroom/classroom-users reset-password "$2") && ok "Temporary password for ${r%%,*}: ${r#*,}  (they choose a new one at next sign-in)" ;;
  remove-user) docker exec keycloak /opt/classroom/classroom-users remove "${2:-}" ;;
  list-users) docker exec keycloak /opt/classroom/classroom-users list | column -t -s, ;;
  logs) if [ "${2:-}" = all ]; then $DC logs -f --tail 100; else docker logs keycloak 2>&1 | grep 'classroom-setup' || true; fi ;;
  backup) cmd_backup ;;
  restore) cmd_restore "${2:-}" ;;
  update) $DC pull && $DC up -d && ok "Updated. Check with: ./manage.sh status" ;;
  stop) $DC stop ;;
  start) $DC up -d ;;
  restart) $DC restart ;;
  uninstall) if [ "${2:-}" = --purge ]; then a=${CONFIRM:-}; [ -n "$a" ] || read -r -p "This DELETES all accounts and settings. Type DELETE: " a < /dev/tty
               [ "$a" = DELETE ] && $DC down -v || echo "Cancelled."; else $DC down && ok "Containers removed; data kept."; fi ;;
  *) usage ;;
esac
