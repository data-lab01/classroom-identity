# Connecting applications to Classroom Identity

*Classroom Identity -- packaged by Robert Bakyayita*

Every application uses **OpenID Connect**. On the identity server, run:
```bash
sudo ./manage.sh app-config <gitlab|jupyterhub|opencloud>
```
It asks for the application's web address (or reads it from `.env`), creates a secret, registers the
application, and prints the lines to paste into the application's settings.

## Classroom GitLab (tested end to end)
1. On the identity server: `sudo ./manage.sh app-config gitlab`
2. Paste the printed lines into `/opt/classroom-gitlab/.env`:
   ```
   SSO_ISSUER_URL=https://login.umu.ac.ug/realms/university
   SSO_CLIENT_ID=gitlab
   SSO_CLIENT_SECRET=...
   SSO_LABEL=Uganda Martyrs University, Nkozi login
   ```
3. On the GitLab server: `sudo ./manage.sh start`
4. The GitLab sign-in page now shows a **"Uganda Martyrs University, Nkozi login"** button. On a person's first
   sign-in, a GitLab account is created for them automatically, with no admin approval needed, because the
   university has already verified who they are. Existing GitLab accounts with the same username are linked.

## Classroom JupyterHub (tested end to end)
1. On the identity server: `sudo ./manage.sh app-config jupyterhub`
2. Paste the printed lines into `/opt/classroom-jupyterhub/.env` and set `AUTH_MODE=sso`:
   ```
   AUTH_MODE=sso
   SSO_ISSUER_URL=https://login.umu.ac.ug/realms/university
   SSO_CLIENT_ID=jupyterhub
   SSO_CLIENT_SECRET=...
   SSO_LABEL=Uganda Martyrs University, Nkozi login
   ```
3. `sudo ./manage.sh start` on the JupyterHub server. Accounts are created at first sign-in, and people with the
   **lecturer** or **staff** role automatically get lecturer rights (edit course materials, see submissions).
   Requires [Classroom JupyterHub 2.0](https://github.com/data-lab01/classroom-jupyterhub) or later.

## Classroom OpenCloud (prepared)
`sudo ./manage.sh app-config opencloud` registers a public client called `opencloud`, with PKCE.
In OpenCloud, set `OC_OIDC_ISSUER` to the printed `SSO_ISSUER_URL`, and `WEB_OIDC_CLIENT_ID=opencloud`.

## Any other application
Moodle, Nextcloud, WordPress, Grafana, OpenCloud's desktop and mobile apps, and SAML applications:
see **[ADDING-APPLICATIONS.md](ADDING-APPLICATIONS.md)** (`./manage.sh app-add`).

## Not possible
| Application | Why |
|---|---|
| Classroom Overleaf | Single sign-on is only available in the paid **Overleaf Server Pro** |
| Classroom RStudio | Single sign-on is only available in the paid **Posit Workbench** |

These keep their own accounts (`manage.sh invite` / `add-users`).
