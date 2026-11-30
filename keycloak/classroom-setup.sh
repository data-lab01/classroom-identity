#!/bin/bash
# =====================================================================
#  Classroom Identity -- automatic configuration (runs at every start; safe to repeat)
#  Packaged by Robert Bakyayita · MIT License
#  Everything is driven by settings in .env. Empty settings = feature switched off.
# =====================================================================
set -uo pipefail
KC="/opt/keycloak/bin/kcadm.sh"
export KCADM_CONFIG=/tmp/kcadm.config
R=${REALM:-university}
log() { echo "[classroom-setup] $*"; }
kc() { "$KC" "$@" --config "$KCADM_CONFIG"; }

# ---- only one configuration run at a time (start-up and "manage.sh apply" may overlap) ----
LOCK=/tmp/classroom-setup.lock
for i in $(seq 1 180); do mkdir "$LOCK" 2>/dev/null && break; sleep 5; done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

# ---- wait for Keycloak and sign in as the bootstrap administrator ----
for i in $(seq 1 120); do
  kc config credentials --server http://localhost:8080 --realm master \
     --user "${KC_BOOTSTRAP_ADMIN_USERNAME:-admin}" --password "${KC_BOOTSTRAP_ADMIN_PASSWORD:-}" >/dev/null 2>&1 && break
  sleep 5
done
kc get realms/master --fields realm >/dev/null 2>&1 || { log "Could not sign in as the administrator -- skipping setup (check KC_ADMIN_PASSWORD in .env)."; exit 0; }

esc() { printf '%s' "$1" | sed 's/&/\&amp;/g;s/</\&lt;/g;s/>/\&gt;/g;s/"/\&quot;/g'; }
first_id() { tr -d '"[] \n' | cut -d, -f1; }   # extract the first id from kcadm csv/json output

# ---- realm, branding and security policy ----
kc get "realms/$R" --fields realm >/dev/null 2>&1 || { kc create realms -s realm="$R" -s enabled=true >/dev/null && log "Created realm '$R'."; }
case "${LOGIN_STYLE:-slate}" in blue) THEME=classroom ;; red) THEME=classroom-red ;; *) THEME=classroom-slate ;; esac
NAME=$(esc "${INSTITUTION_NAME:-University}")
HTML="<strong class=\"cr-inst\">$NAME</strong><span class=\"cr-tag\">$(esc "${LOGIN_TAGLINE:-One login for all university research and teaching services}")</span><span class=\"cr-help\">$(esc "${LOGIN_HELP:-Need help? Contact the ICT Help Desk.}")</span>"
kc update "realms/$R" \
  -s "displayName=${INSTITUTION_NAME:-University}" -s "displayNameHtml=$HTML" \
  -s loginTheme="$THEME" -s registrationAllowed=false -s rememberMe=true \
  -s resetPasswordAllowed="$([ -n "${SMTP_HOST:-}" ] && echo true || echo false)" \
  -s bruteForceProtected=true -s failureFactor=5 -s waitIncrementSeconds=60 -s maxFailureWaitSeconds=900 \
  -s "passwordPolicy=length(10) and notUsername and notEmail" -s sslRequired=external \
  -s "accessTokenLifespan=300" -s "ssoSessionIdleTimeout=28800" >/dev/null
kc update realms/master -s bruteForceProtected=true -s failureFactor=5 -s sslRequired=external -s loginTheme="$THEME" \
  -s "displayName=${INSTITUTION_NAME:-University} -- administration" \
  -s "displayNameHtml=<strong class=\"cr-inst\">$NAME</strong><span class=\"cr-tag\">Identity administration</span>" >/dev/null
# Sign-in page text (slate style) -- per-realm messages, so every line is editable in .env
kc create "realms/$R/localization/en" \
  -s "classroomBrand=${INSTITUTION_NAME:-University}" \
  -s "classroomHeadline=${LOGIN_TAGLINE:-One login for all university research and teaching services.}" \
  -s "classroomFeatures=${LOGIN_FEATURES:-Sign in once for every research and teaching service;Use your home university account (eduGAIN);Protected by university security policies}" \
  -s "classroomSubtitle=${LOGIN_SUBTITLE:-Students and staff sign in with their university account.}" \
  -s "classroomNotice=${LOGIN_NOTICE:-Authorised users only. All activity is logged.}" >/dev/null 2>&1 \
  || log "WARNING: could not set the sign-in page text."
kc create realms/master/localization/en \
  -s "classroomBrand=${INSTITUTION_NAME:-University}" \
  -s "classroomHeadline=Identity and access administration." \
  -s "classroomFeatures=Manage login sources and connected applications;Review users, roles and sessions;Reachable only from the university network" \
  -s "classroomSubtitle=Administrator access only." \
  -s "classroomNotice=Authorised administrators only. All activity is logged." >/dev/null 2>&1 || true
if [ -n "${SMTP_HOST:-}" ]; then
  kc update "realms/$R" -s "smtpServer.host=$SMTP_HOST" -s "smtpServer.port=${SMTP_PORT:-587}" -s "smtpServer.from=${SMTP_FROM:-}" \
     -s "smtpServer.auth=$([ -n "${SMTP_USER:-}" ] && echo true || echo false)" -s "smtpServer.user=${SMTP_USER:-}" \
     -s "smtpServer.password=${SMTP_PASS:-}" -s "smtpServer.starttls=true" >/dev/null && log "Email: on"
fi
for role in student lecturer staff; do kc create roles -r "$R" -s name=$role >/dev/null 2>&1 || true; done
# "roles" claim (student / lecturer / staff) for every application: a default client scope
if ! kc get client-scopes -r "$R" --fields name --format csv --noquotes 2>/dev/null | grep -qx roles-claim; then
  kc create client-scopes -r "$R" -s name=roles-claim -s protocol=openid-connect \
    -s 'description=University roles (student, lecturer, staff) as a simple "roles" claim' \
    -s 'attributes."include.in.token.scope"=false' >/dev/null 2>&1
  SID=$(kc get client-scopes -r "$R" --fields id,name --format csv --noquotes | grep ',roles-claim$' | cut -d, -f1)
  kc create "client-scopes/$SID/protocol-mappers/models" -r "$R" -s name=roles -s protocol=openid-connect \
    -s protocolMapper=oidc-usermodel-realm-role-mapper \
    -s 'config={"claim.name":"roles","multivalued":"true","jsonType.label":"String","id.token.claim":"true","access.token.claim":"true","userinfo.token.claim":"true"}' >/dev/null 2>&1
  kc update "realms/$R/default-default-client-scopes/$SID" -r "$R" >/dev/null 2>&1
  log "Roles claim added for applications."
fi
log "Realm '$R' branded as '${INSTITUTION_NAME:-University}'; self-registration off; brute-force protection on."

# ---- application clients (OpenID Connect) ----
ensure_client() {  # clientId redirectUri secret [public]
  local cid=$1 redirect=$2 secret=$3 public=${4:-false} id
  id=$(kc get clients -r "$R" -q clientId="$cid" --fields id --format csv --noquotes 2>/dev/null | first_id)
  local args=(-s "clientId=$cid" -s protocol=openid-connect -s enabled=true -s "publicClient=$public"
              -s standardFlowEnabled=true -s directAccessGrantsEnabled=false -s implicitFlowEnabled=false
              -s "redirectUris=[\"$redirect\"]" -s 'webOrigins=["+"]' -s 'attributes."pkce.code.challenge.method"=S256'
              -s "attributes.\"post.logout.redirect.uris\"=+")
  [ "$public" = false ] && args+=(-s "secret=$secret")
  local out
  if [ -z "$id" ]; then
    if out=$(kc create clients -r "$R" "${args[@]}" 2>&1); then log "App connected: $cid"; else log "WARNING: could not connect app '$cid': $out"; fi
  else out=$(kc update "clients/$id" -r "$R" "${args[@]}" 2>&1) || log "WARNING: could not update app '$cid': $out"; fi
}
[ -n "${GITLAB_HOST:-}" ]     && [ -n "${GITLAB_CLIENT_SECRET:-}" ]     && ensure_client gitlab     "https://$GITLAB_HOST/users/auth/openid_connect/callback" "$GITLAB_CLIENT_SECRET"
[ -n "${JUPYTERHUB_HOST:-}" ] && [ -n "${JUPYTERHUB_CLIENT_SECRET:-}" ] && ensure_client jupyterhub "https://$JUPYTERHUB_HOST/hub/oauth_callback"              "$JUPYTERHUB_CLIENT_SECRET"
[ -n "${OPENCLOUD_HOST:-}" ]  && ensure_client opencloud "https://$OPENCLOUD_HOST/*" "" true

# ---- identity providers ----
idp_exists() { kc get "identity-provider/instances/$1" -r "$R" --fields alias >/dev/null 2>&1; }
idp_upsert() {  # alias providerId displayName [extra -s args...]
  local alias=$1 pid=$2 dn=$3; shift 3
  local base=(-s "alias=$alias" -s "providerId=$pid" -s "displayName=$dn" -s enabled=true -s trustEmail=true
              -s 'config.syncMode=FORCE' -s firstBrokerLoginFlowAlias="first broker login" "$@")
  local out
  if idp_exists "$alias"; then out=$(kc update "identity-provider/instances/$alias" -r "$R" "${base[@]}" 2>&1) || log "WARNING: could not update login option '$dn': $out"
  elif out=$(kc create identity-provider/instances -r "$R" "${base[@]}" 2>&1); then log "Login option added: $dn"
  else log "WARNING: could not add login option '$dn': $out -- check its settings in .env"; fi
}
mapper_upsert() {  # alias name type configJSON
  local alias=$1 name=$2 type=$3 cfg=$4
  kc get "identity-provider/instances/$alias/mappers" -r "$R" --fields name --format csv --noquotes 2>/dev/null | grep -qx "$name" && return 0
  kc create "identity-provider/instances/$alias/mappers" -r "$R" -s "name=$name" -s "identityProviderAlias=$alias" \
     -s "identityProviderMapper=$type" -s "config=$cfg" >/dev/null
}
OID_EPPN="urn:oid:1.3.6.1.4.1.5923.1.1.1.6"; OID_AFFIL="urn:oid:1.3.6.1.4.1.5923.1.1.1.1"
OID_MAIL="urn:oid:0.9.2342.19200300.100.1.3"; OID_GIVEN="urn:oid:2.5.4.42"; OID_SN="urn:oid:2.5.4.4"

# SAML federation / eduGAIN (national federation hub, or one university's IdP)
if [ -n "${SAML_IDP_METADATA_URL:-}" ]; then
  # Import the federation/IdP metadata (sign-in URL, signing certificates, bindings) ...
  META=$(kc create identity-provider/import-config -r "$R" -s providerId=saml -s "fromUrl=$SAML_IDP_METADATA_URL" -o 2>/dev/null)
  imported=()
  while IFS= read -r line; do
    if [[ $line =~ ^[[:space:]]*\"([A-Za-z]+)\"[[:space:]]*:[[:space:]]*\"(.*)\",?[[:space:]]*$ ]]; then
      imported+=(-s "config.${BASH_REMATCH[1]}=${BASH_REMATCH[2]}")
    fi
  done <<< "$META"
  if [ ${#imported[@]} -eq 0 ]; then
    log "WARNING: could not read SAML metadata from $SAML_IDP_METADATA_URL -- SAML login not changed."
  else
  # ... then apply the classroom security settings on top of it.
  # Single logout to the home university is off by default: many federation IdPs do not support it,
  # and a failed logout there shows users an error page. Signing out still ends the session here
  # and in all connected applications. Set SAML_SINGLE_LOGOUT=true to also sign out at the home IdP.
  slo=(); [ "${SAML_SINGLE_LOGOUT:-false}" = true ] || slo=(-s "config.singleLogoutServiceUrl=")
  idp_upsert saml-federation saml "${SAML_IDP_NAME:-University login (SAML)}" "${imported[@]}" "${slo[@]}" \
    -s "config.metadataDescriptorUrl=$SAML_IDP_METADATA_URL" -s config.useMetadataDescriptorUrl=true \
    -s config.validateSignature=true -s config.wantAssertionsSigned="${SAML_WANT_ASSERTIONS_SIGNED:-false}" \
    -s config.postBindingResponse=true -s config.postBindingAuthnRequest=true -s config.wantAuthnRequestsSigned=true \
    -s config.principalType=ATTRIBUTE -s "config.principalAttribute=$OID_EPPN" \
    -s "config.nameIDPolicyFormat=urn:oasis:names:tc:SAML:2.0:nameid-format:persistent" \
    -s "config.attributeConsumingServiceName=${INSTITUTION_NAME:-University} research services" \
    -s "config.entityId=${KC_HOSTNAME%/}/realms/$R"
  mapper_upsert saml-federation email     saml-user-attribute-idp-mapper "{\"syncMode\":\"FORCE\",\"attribute.name\":\"$OID_MAIL\",\"user.attribute\":\"email\"}"
  mapper_upsert saml-federation firstName saml-user-attribute-idp-mapper "{\"syncMode\":\"FORCE\",\"attribute.name\":\"$OID_GIVEN\",\"user.attribute\":\"firstName\"}"
  mapper_upsert saml-federation lastName  saml-user-attribute-idp-mapper "{\"syncMode\":\"FORCE\",\"attribute.name\":\"$OID_SN\",\"user.attribute\":\"lastName\"}"
  for pair in student:student faculty:lecturer staff:staff employee:staff; do
    mapper_upsert saml-federation "role-${pair%%:*}" saml-role-idp-mapper \
      "{\"syncMode\":\"FORCE\",\"attribute.name\":\"$OID_AFFIL\",\"attribute.value\":\"${pair%%:*}\",\"role\":\"${pair#*:}\"}"
  done
  fi
fi

# Microsoft Entra ID (Microsoft 365)
if [ -n "${MICROSOFT_CLIENT_ID:-}" ] && [ -n "${MICROSOFT_TENANT_ID:-}" ]; then
  T=$MICROSOFT_TENANT_ID
  idp_upsert microsoft oidc "${MICROSOFT_LOGIN_NAME:-Microsoft 365 (university account)}" \
    -s "config.clientId=$MICROSOFT_CLIENT_ID" -s "config.clientSecret=${MICROSOFT_CLIENT_SECRET:-}" \
    -s "config.authorizationUrl=https://login.microsoftonline.com/$T/oauth2/v2.0/authorize" \
    -s "config.tokenUrl=https://login.microsoftonline.com/$T/oauth2/v2.0/token" \
    -s "config.jwksUrl=https://login.microsoftonline.com/$T/discovery/v2.0/keys" \
    -s "config.issuer=https://login.microsoftonline.com/$T/v2.0" -s config.useJwksUrl=true -s config.validateSignature=true \
    -s "config.defaultScope=openid profile email" -s config.clientAuthMethod=client_secret_post -s config.pkceEnabled=true -s config.pkceMethod=S256
fi

# Google Workspace
if [ -n "${GOOGLE_CLIENT_ID:-}" ]; then
  idp_upsert google google "${GOOGLE_LOGIN_NAME:-Google (university account)}" \
    -s "config.clientId=$GOOGLE_CLIENT_ID" -s "config.clientSecret=${GOOGLE_CLIENT_SECRET:-}" \
    -s "config.hostedDomain=${GOOGLE_HOSTED_DOMAIN:-}" -s "config.defaultScope=openid profile email"
fi

# Campus directory: LDAP / Active Directory (read-only)
if [ -n "${LDAP_URL:-}" ]; then
  RID=$(kc get "realms/$R" --fields id --format csv --noquotes | first_id)
  CID=$(kc get components -r "$R" -q name=campus-directory --fields id --format csv --noquotes 2>/dev/null | first_id)
  if [ "${LDAP_VENDOR:-ad}" = ad ]; then UA=${LDAP_USERNAME_ATTRIBUTE:-sAMAccountName}; UU=${LDAP_UUID_ATTRIBUTE:-objectGUID}; OC=${LDAP_USER_OBJECT_CLASSES:-person, organizationalPerson, user}; RDN=cn
  else UA=${LDAP_USERNAME_ATTRIBUTE:-uid}; UU=${LDAP_UUID_ATTRIBUTE:-entryUUID}; OC=${LDAP_USER_OBJECT_CLASSES:-inetOrgPerson}; RDN=$UA; fi
  cargs=(-s name=campus-directory -s providerId=ldap -s providerType=org.keycloak.storage.UserStorageProvider -s "parentId=$RID"
    -s "config.vendor=[\"${LDAP_VENDOR:-ad}\"]" -s "config.connectionUrl=[\"$LDAP_URL\"]" -s "config.bindDn=[\"${LDAP_BIND_DN:-}\"]"
    -s "config.bindCredential=[\"${LDAP_BIND_PASSWORD:-}\"]" -s "config.usersDn=[\"${LDAP_USERS_DN:-}\"]"
    -s "config.usernameLDAPAttribute=[\"$UA\"]" -s "config.rdnLDAPAttribute=[\"$RDN\"]" -s "config.uuidLDAPAttribute=[\"$UU\"]"
    -s "config.userObjectClasses=[\"$OC\"]" -s 'config.editMode=["READ_ONLY"]' -s 'config.importEnabled=["true"]'
    -s 'config.searchScope=["2"]' -s 'config.authType=["simple"]' -s 'config.enabled=["true"]' -s 'config.pagination=["true"]'
    -s 'config.trustEmail=["true"]' -s 'config.changedSyncPeriod=["3600"]' -s 'config.fullSyncPeriod=["-1"]')
  if [ -z "$CID" ]; then
    if out=$(kc create components -r "$R" "${cargs[@]}" 2>&1); then log "Login option added: campus directory ($LDAP_URL)"; else log "WARNING: could not connect the campus directory: $out"; fi
    CID=$(kc get components -r "$R" -q name=campus-directory --fields id --format csv --noquotes | first_id)
  else kc update "components/$CID" -r "$R" "${cargs[@]}" >/dev/null; fi
  # first name from givenName (some directories put the full name in cn)
  FN=$(kc get components -r "$R" -q parent="$CID" -q name="first name" --fields id --format csv --noquotes 2>/dev/null | first_id)
  [ -n "$FN" ] && kc update "components/$FN" -r "$R" -s 'config."ldap.attribute"=["givenName"]' >/dev/null 2>&1
  # everyone from the directory gets a default role (e.g. student or staff)
  kc get components -r "$R" -q name=default-role --fields id --format csv --noquotes 2>/dev/null | grep -q . || \
    kc create components -r "$R" -s name=default-role -s providerId=hardcoded-ldap-role-mapper \
      -s providerType=org.keycloak.storage.ldap.mappers.LDAPStorageMapper -s "parentId=$CID" \
      -s "config.role=[\"${LDAP_DEFAULT_ROLE:-student}\"]" >/dev/null
fi

# ---- login sources whose settings were removed from .env are switched off (kept, not deleted) ----
disable_idp() {
  idp_exists "$1" || return 0
  kc get "identity-provider/instances/$1" -r "$R" --fields enabled --format csv --noquotes 2>/dev/null | grep -q true || return 0
  kc update "identity-provider/instances/$1" -r "$R" -s enabled=false >/dev/null 2>&1 && log "Login option switched off: $1"
}
[ -z "${SAML_IDP_METADATA_URL:-}" ] && disable_idp saml-federation
{ [ -z "${MICROSOFT_CLIENT_ID:-}" ] || [ -z "${MICROSOFT_TENANT_ID:-}" ]; } && disable_idp microsoft
[ -z "${GOOGLE_CLIENT_ID:-}" ] && disable_idp google
if [ -z "${LDAP_URL:-}" ]; then
  CID=$(kc get components -r "$R" -q name=campus-directory --fields id --format csv --noquotes 2>/dev/null | first_id)
  if [ -n "$CID" ] && kc get "components/$CID" -r "$R" 2>/dev/null | grep -A1 '"enabled"' | grep -q '"true"'; then
    kc update "components/$CID" -r "$R" -s 'config.enabled=["false"]' >/dev/null 2>&1 && log "Login option switched off: campus directory"
  fi
fi

log "Setup complete."
