#!/bin/bash
# Classroom Identity entrypoint. "get-kit" copies the deployment kit; anything else starts Keycloak
# exactly as the official image does, with the classroom configuration applied in the background.
if [ "${1:-}" = "get-kit" ]; then shift; exec /opt/classroom/get-kit "$@"; fi
/opt/classroom/classroom-setup.sh &
exec /opt/keycloak/bin/kc.sh "$@"
