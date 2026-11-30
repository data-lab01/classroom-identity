# ---- Build stage: optimised Keycloak for PostgreSQL with the classroom theme ----
FROM quay.io/keycloak/keycloak:26.8.2 AS builder
ENV KC_DB=postgres KC_HEALTH_ENABLED=true KC_METRICS_ENABLED=false
COPY --chown=1000:0 themes/ /opt/keycloak/themes/
RUN /opt/keycloak/bin/kc.sh build

# ---- Runtime ----
FROM quay.io/keycloak/keycloak:26.8.2
LABEL org.opencontainers.image.title="Classroom Identity" \
      org.opencontainers.image.description="Keycloak single sign-on for universities: SAML federations / eduGAIN, LDAP / Active Directory, Microsoft 365, Google and local accounts; branded login; ready-made app connections." \
      org.opencontainers.image.authors="Robert Bakyayita" \
      org.opencontainers.image.vendor="Robert Bakyayita" \
      org.opencontainers.image.version="1.0.0" \
      org.opencontainers.image.licenses="MIT AND Apache-2.0" \
      org.opencontainers.image.source="https://github.com/data-lab01/classroom-identity"
COPY --from=builder /opt/keycloak/ /opt/keycloak/
ENV KC_DB=postgres KC_HEALTH_ENABLED=true
COPY --chown=1000:0 LICENSE classroom-setup.sh classroom-users classroom-apps entrypoint.sh get-kit /opt/classroom/
COPY --chown=1000:0 kit/ /opt/classroom/kit/
USER 0
RUN chmod 755 /opt/classroom/*.sh /opt/classroom/classroom-users /opt/classroom/classroom-apps /opt/classroom/get-kit && ln -s /opt/classroom/classroom-users /usr/local/bin/classroom-users 2>/dev/null || true
USER 1000
ENTRYPOINT ["/opt/classroom/entrypoint.sh"]
CMD ["start", "--optimized"]
