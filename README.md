# Classroom Identity

*Packaged by **Robert Bakyayita** · MIT License (kit) · Keycloak is Apache-2.0*

**One university login for all your research and teaching services**, built on **Keycloak**.
Students and staff sign in with the account they already have, whether that's an eduGAIN /
SAML federation account, the campus directory, or Microsoft 365 / Google. Applications such as
Classroom GitLab trust that single login.

**Features**
- **Keycloak 26.8**, with PostgreSQL and automatic HTTPS (Caddy)
- **Four login sources, each switched on by filling in a few lines in `.env`:**
  1. **SAML federation / eduGAIN**: through your national federation hub, or one university's IdP.
     Maps eduPersonPrincipalName, mail, givenName, sn and **eduPersonAffiliation → roles** (student, lecturer, staff).
  2. **Campus directory**: Active Directory or LDAP (read-only)
  3. **Microsoft 365 (Entra ID)** and **Google Workspace**
  4. **Local accounts** for guests and visiting researchers, with printable login slips
- **Ready-made app connections**: Classroom GitLab (tested end to end), JupyterHub and OpenCloud,
  plus **any other application** (Moodle, Nextcloud, WordPress, Grafana, SAML apps) with one command
- A **professional, branded sign-in page** in three styles. All the text can be edited in `.env`.
- **Security by default**: self-registration off, brute-force lockout, a password policy, signed SAML required,
  and the **admin console restricted to the university network**

The example settings are for **Uganda Martyrs University, Nkozi**.

Docker image: [`wamarobert/classroom-identity`](https://hub.docker.com/r/wamarobert/classroom-identity) (linux/amd64 and linux/arm64)

---

## What you need
- A Linux server (Ubuntu 22.04 or 24.04 recommended) with Docker. The installer can install Docker for you.
- 2 CPU cores, **4 GB of RAM** and 20 GB of disk (more for very large institutions)
- Ports **80** and **443**
- A domain name such as `login.umu.ac.ug`. Federations require HTTPS with a real certificate.

## Install (for system administrators)
```bash
# 1. Get the deployment kit out of the image
sudo docker run --rm -u 0 -v /opt/classroom-identity:/kit wamarobert/classroom-identity:1.0.0 get-kit

# 2. Run the installer (it asks for the institution name and the login web address)
sudo bash /opt/classroom-identity/install.sh
```
The installer generates the admin and database passwords, starts everything and applies the
configuration. It finishes by printing the **admin console** address and password.

**Unattended install:**
```bash
sudo bash /opt/classroom-identity/install.sh --yes --name "Uganda Martyrs University, Nkozi" --host login.umu.ac.ug
```

## Turning on login sources
Edit `/opt/classroom-identity/.env`, fill in the section you need, and run `sudo ./manage.sh apply`.
To switch a source **off**, empty its settings and run `apply` again. The configuration is kept, so switching
it back on is easy.

| Login source | Settings in `.env` | Guide |
|---|---|---|
| SAML federation / eduGAIN | `SAML_IDP_METADATA_URL`, `SAML_IDP_NAME` | [docs/FEDERATION-GUIDE.md](docs/FEDERATION-GUIDE.md) |
| Active Directory / LDAP | `LDAP_URL`, `LDAP_VENDOR`, `LDAP_BIND_DN`, `LDAP_BIND_PASSWORD`, `LDAP_USERS_DN`, `LDAP_DEFAULT_ROLE` | below |
| Microsoft 365 | `MICROSOFT_TENANT_ID`, `MICROSOFT_CLIENT_ID`, `MICROSOFT_CLIENT_SECRET` | below |
| Google Workspace | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_HOSTED_DOMAIN` | below |
| Local accounts | always available: `./manage.sh add-users <file> [student\|lecturer\|staff]` | below |

**Active Directory example:**
```
LDAP_URL=ldaps://dc1.umu.ac.ug:636
LDAP_VENDOR=ad
LDAP_BIND_DN=CN=svc-keycloak,OU=Service Accounts,DC=umu,DC=ac,DC=ug
LDAP_BIND_PASSWORD=...
LDAP_USERS_DN=OU=People,DC=umu,DC=ac,DC=ug
LDAP_DEFAULT_ROLE=staff
```
Use a read-only service account. Users sign in with their usual campus username and password.

**Microsoft 365:** in the Entra admin centre, register an app with the redirect URI
`https://<KEYCLOAK_HOST>/realms/university/broker/microsoft/endpoint`, then copy its tenant ID, client ID and secret into `.env`.

**Google Workspace:** create an OAuth client with the redirect URI `https://<KEYCLOAK_HOST>/realms/university/broker/google/endpoint`.
Set `GOOGLE_HOSTED_DOMAIN` so that only university accounts are accepted.

**Local accounts** (guests, visiting researchers): make a file with one person per line,
`username, Full Name, email`. The email is optional. If it's missing, the person is asked for it at their first sign-in.
```bash
sudo ./manage.sh add-users guests.txt staff
```
This saves `logins/<date>.csv` and **printable slips** (`.html`). On their first sign-in, people choose their own password.

## Connecting applications
**Classroom kits** have ready-made settings:
```bash
sudo ./manage.sh app-config gitlab        # also: jupyterhub, opencloud
```
This registers the application and prints the lines to paste into that application's `.env`.
See [docs/CONNECTING-APPS.md](docs/CONNECTING-APPS.md).

**Any other application** (Moodle, Nextcloud, OpenCloud apps, WordPress, Grafana and others):
```bash
sudo ./manage.sh app-add moodle https://moodle.umu.ac.ug/admin/oauth2callback.php
sudo ./manage.sh app-add-saml <entity-id> <acs-url>        # SAML-only applications
```
This prints the client ID, the secret and the endpoints, and saves them in `apps/<name>.txt`. Applications receive the
username, email, name and a **`roles`** claim (`student`, `lecturer`, `staff`).
Step-by-step examples: **[docs/ADDING-APPLICATIONS.md](docs/ADDING-APPLICATIONS.md)**

| Application | Single sign-on |
|---|---|
| Classroom GitLab | ✅ Supported and tested end to end (university login → GitLab) |
| Classroom JupyterHub | ✅ Supported (client prepared; enable with the next JupyterHub kit release) |
| Classroom OpenCloud | ✅ Supported (client prepared) |
| Classroom Overleaf | ❌ Not possible: SSO is only available in the paid Overleaf Server Pro |
| Classroom RStudio | ❌ Not possible: SSO is only available in the paid Posit Workbench |

## Customising the sign-in page
Choose a style and the text in `.env`, then run `sudo ./manage.sh apply` and reload the page.

| `LOGIN_STYLE` | Look |
|---|---|
| `slate` *(default)* | Two panels in warm charcoal. The institution, headline and feature list are on the left; the sign-in form is on the right. |
| `red` | A centred white card on a light background, with red accents |
| `blue` | Two panels with a deep-blue institution panel |

| Setting | Where it appears |
|---|---|
| `INSTITUTION_NAME` | The institution name (all styles), on the login slips and in the admin console |
| `LOGIN_TAGLINE` | The large headline (slate) or the line under the name (red and blue) |
| `LOGIN_FEATURES` | The feature list on the left (slate). Separate the items with `;` |
| `LOGIN_SUBTITLE` | The line under "Sign in" (slate) |
| `LOGIN_NOTICE` | The notice at the bottom of the form, e.g. "Authorised users only. All activity is logged." (slate) |
| `LOGIN_HELP` | The help text (red and blue) |

The **admin console login** uses the same style, with administrator wording. All styles work on phones and
stay readable in light and dark mode.

## Administration: `manage.sh`
| Command | What it does |
|---|---|
| `sudo ./manage.sh status` | Health, active login sources, connected apps, number of accounts, last backup |
| `sudo ./manage.sh apply` | Apply the settings in `.env` now |
| `sudo ./manage.sh federation-metadata` | Save this service's SAML metadata, to register with your federation or eduGAIN |
| `sudo ./manage.sh app-config <app>` | Connect Classroom GitLab, JupyterHub or OpenCloud |
| `sudo ./manage.sh app-add <name> <redirect-url> [--public]` | Connect any OpenID Connect application |
| `sudo ./manage.sh app-add-saml <entity-id> <acs-url>` | Connect a SAML application |
| `sudo ./manage.sh app-list` / `app-info <name>` / `app-remove <name>` | Manage connected applications |
| `sudo ./manage.sh add-users <file> [role]` | Local accounts, with printable slips |
| `sudo ./manage.sh reset-password <user>` / `remove-user` / `list-users` | Account administration |
| `sudo ./manage.sh backup` / `restore <folder>` | Database backup and restore (keeps the last 7) |
| `sudo ./manage.sh update` / `stop` / `start` / `restart` / `uninstall` | Service control |

**Admin console:** `https://<KEYCLOAK_HOST>/admin`, user `admin`. By default it's reachable **only from private
university networks** (`ADMIN_ALLOWED_IPS=private_ranges`). Add your VPN range if needed, for example
`ADMIN_ALLOWED_IPS=private_ranges 196.43.128.0/24`.

**Nightly backups:** run `sudo crontab -e` and add this line:
`0 2 * * * cd /opt/classroom-identity && ./manage.sh backup >> backups/backup.log 2>&1`

## Security (tested)
| Check | Result |
|---|---|
| A forged SAML response (identity changed after signing) | ✅ Rejected: "Invalid signature in response from identity provider". No account is created. |
| A wrong password at the home university | ✅ Rejected by the home IdP. The user never reaches the university service. |
| Self-registration | ✅ Off. There's no "Register" link, and the registration endpoint is refused. |
| Brute force (5 wrong passwords) | ✅ Account temporarily locked. Even the correct password is refused while it's locked. |
| Admin console from outside the allowed networks | ✅ Blocked with 403 |
| Roles from the federation | ✅ `eduPersonAffiliation`: student → `student`, faculty → `lecturer`, staff or employee → `staff` |
| An application using a wrong client secret | ✅ Rejected (401) |
| Sending a sign-in to an unregistered address | ✅ Refused ("Invalid parameter: redirect_uri") |
| Signing out | ✅ Ends the session here and in connected apps. A new sign-in is required afterwards. |

## Building the image yourself
The image is built from [`keycloak/`](keycloak). It's the official Keycloak image plus the classroom themes,
the setup scripts and the deployment kit.
```bash
git clone https://github.com/data-lab01/classroom-identity.git && cd classroom-identity
./sync-kit.sh                                   # copy the kit into keycloak/kit/ (needed for get-kit)
docker buildx build --platform linux/amd64,linux/arm64 \
  -t <your-dockerhub-user>/classroom-identity:1.0.0 --push keycloak
```
| Folder or file | Contents |
|---|---|
| `keycloak/Dockerfile` | Builds on `quay.io/keycloak/keycloak` (pinned version), optimised for PostgreSQL |
| `keycloak/themes/` | The `classroom-slate`, `classroom-red` and `classroom` (blue) login themes |
| `keycloak/classroom-setup.sh` | Applies `.env` at every start: realm, security, login sources, apps, page text |
| `keycloak/classroom-users`, `keycloak/classroom-apps` | Local accounts, and application connections |
| `docker-compose.yml`, `Caddyfile`, `.env.example`, `install.sh`, `manage.sh` | The deployment kit |

**Automated builds with GitHub Actions:** the workflow in
[`.github/workflows/docker-publish.yml`](.github/workflows/docker-publish.yml) builds and publishes both
platforms whenever you push a version tag. Add two repository secrets, **`DOCKERHUB_USERNAME`** and
**`DOCKERHUB_TOKEN`** (a Docker Hub access token), then run:
```bash
git tag v1.0.1 && git push origin v1.0.1
```

**Upgrading Keycloak:** change the version in both `FROM` lines of `keycloak/Dockerfile`. Then test sign-in,
SAML and the themes before publishing. The slate theme includes a copy of Keycloak's page template, so compare
it with the new version's template.

## Troubleshooting
- **Start with** `sudo ./manage.sh status` and `sudo ./manage.sh logs`. Setup problems are reported as `WARNING` lines,
  with the reason.
- **"Could not send authentication request":** the SAML metadata couldn't be read. Check `SAML_IDP_METADATA_URL`, then run `apply`.
- **An error page from the home university when signing out:** that IdP doesn't accept single logout. Keep
  `SAML_SINGLE_LOGOUT=false` (the default). Signing out still ends the session here and in all connected apps.
- **An application says "Invalid parameter: redirect_uri":** the redirect URL differs from the registered one.
  See [docs/ADDING-APPLICATIONS.md](docs/ADDING-APPLICATIONS.md).
- **A user signs in but has no role:** their home IdP didn't send `eduPersonAffiliation`. Ask the federation to release
  it, which is part of the REFEDS Research & Scholarship category.

---

## License
The deployment kit and scripts are released under the [MIT License](LICENSE). © 2026 Robert Bakyayita.
Keycloak is © the Keycloak authors (Apache-2.0). This project isn't affiliated with or endorsed by Keycloak, Red Hat,
GÉANT/eduGAIN, Microsoft or Google.

Packaged by **Robert Bakyayita**. Companion projects:
[Classroom GitLab](https://github.com/data-lab01/classroom-gitlab) ·
[Classroom RStudio](https://github.com/data-lab01/classroom-rstudio) ·
[Classroom Overleaf](https://github.com/data-lab01/classroom-overleaf) ·
[Classroom JupyterHub](https://github.com/data-lab01/classroom-jupyterhub)
