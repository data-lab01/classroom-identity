# Adding applications to the university login

*Classroom Identity -- packaged by Robert Bakyayita*

Any application that supports **OpenID Connect (OIDC)**, **OAuth 2.0** or **SAML 2.0** can use the
university login. Users then sign in once with their eduGAIN, campus-directory, Microsoft/Google or
guest account, and are recognised by every connected application.

---

## The two-minute version
On the identity server (`/opt/classroom-identity`):
```bash
sudo ./manage.sh app-add <name> <redirect-url>
```
For example:
```bash
sudo ./manage.sh app-add moodle https://moodle.umu.ac.ug/admin/oauth2callback.php
```
This prints everything the application needs, and saves it in `apps/<name>.txt` (readable by root only):

| Setting | Example | What it is |
|---|---|---|
| `client_id` | `moodle` | The application's name at the identity server |
| `client_secret` | *(40 random characters)* | A password the application uses to talk to the identity server |
| `issuer` | `https://login.umu.ac.ug/realms/university` | The address of the university login |
| `discovery_url` | `…/.well-known/openid-configuration` | Most applications only need this, and they find everything else automatically |
| `authorization_url`, `token_url`, `userinfo_url`, `logout_url` | `…/protocol/openid-connect/…` | For applications that ask for each address separately |
| `scopes` | `openid profile email roles` | What the application asks for |
| `username_claim` | `preferred_username` | Which value to use as the username |
| `roles_claim` | `roles` | Contains `student`, `lecturer` or `staff` |

Copy these into the application's **OpenID Connect / OAuth2 / SSO** settings page. Done.

### What applications receive about each user
| Claim | Example |
|---|---|
| `preferred_username` | `s.nakato@umu.ac.ug` (eduGAIN), `m.kato` (campus directory) |
| `email` | `s.nakato@umu.ac.ug` |
| `given_name`, `family_name`, `name` | `Sarah`, `Nakato`, `Sarah Nakato` |
| `roles` | `["student"]`, `["lecturer"]` or `["staff"]`, plus internal roles that applications can ignore |

Use `roles` to give lecturers or staff extra rights in the application (for example, Moodle "course creator").

### Managing applications
```bash
sudo ./manage.sh app-list               # all connected applications
sudo ./manage.sh app-info <name>        # show the settings again (including the secret)
sudo ./manage.sh app-remove <name>      # disconnect an application
```

### Finding the redirect URL
The **redirect URL** (also called "callback URL" or "reply URL") is where the university login sends users back
to. Every application documents its own, and it's usually shown on the application's SSO settings page. Use
exactly what the application shows, including `https://`. For security, sign-ins can only return to the
addresses you register.

Some applications run entirely in the browser or on a phone and can't keep a secret. Add those with `--public`:
```bash
sudo ./manage.sh app-add my-web-app https://app.umu.ac.ug/callback --public
```

---

## Examples

> The setting names below come from each application's documentation at the time of writing.
> Menus and names can differ between versions, so check them against the version you run.

### OpenCloud (file sharing and collaboration)
OpenCloud is built around OpenID Connect, so it works naturally with the university login. On the identity server:
```bash
sudo ./manage.sh app-config opencloud            # browser client (public, PKCE), named "opencloud"
# Desktop and mobile apps, if you use them (public clients):
sudo ./manage.sh app-add opencloud-desktop http://127.0.0.1 --public
sudo ./manage.sh app-add opencloud-android oc://android.opencloud.eu --public
sudo ./manage.sh app-add opencloud-ios oc://ios.opencloud.eu --public
```
In OpenCloud's environment settings, point it at the university login instead of its built-in login:
```
OC_OIDC_ISSUER=https://login.umu.ac.ug/realms/university
WEB_OIDC_CLIENT_ID=opencloud
OC_EXCLUDE_RUN_SERVICES=idp                 # don't run OpenCloud's own login service
PROXY_AUTOPROVISION_ACCOUNTS=true           # create OpenCloud accounts at first sign-in
PROXY_USER_OIDC_CLAIM=preferred_username
PROXY_ROLE_ASSIGNMENT_DRIVER=oidc
PROXY_ROLE_ASSIGNMENT_OIDC_CLAIM=roles      # map student / lecturer / staff to OpenCloud roles
```
Map the university roles to OpenCloud roles in OpenCloud's role-assignment settings: for example `staff`
and `lecturer` to "Space Admin", and `student` to "User".

### Nextcloud
1. Install the **OpenID Connect user backend** app (`user_oidc`) from the Nextcloud app store.
2. On the identity server: `sudo ./manage.sh app-add nextcloud https://cloud.umu.ac.ug/apps/user_oidc/code`
3. In Nextcloud, go to **Administration → OpenID Connect**, add a provider, and enter the identifier
   (for example "University login"), the `client_id`, the `client_secret` and the `discovery_url`.
   Set the user ID mapping to `preferred_username`.

### Moodle
1. On the identity server: `sudo ./manage.sh app-add moodle https://moodle.umu.ac.ug/admin/oauth2callback.php`
2. In Moodle, go to **Site administration → Server → OAuth 2 services → Custom**, and enter the `client_id`,
   the `client_secret` and the service base URL (`issuer`). Moodle reads the rest from the discovery document.
3. Under **Configure endpoints**, check the endpoints, and under **Configure user field mappings** map
   `preferred_username → username`, `email → email`, `given_name → firstname` and `family_name → lastname`.
4. Enable **Site administration → Plugins → Authentication → OAuth 2**. Users now see a
   "University login" button on Moodle's login page.

### WordPress (department or research-group websites)
1. Install a plugin such as **OpenID Connect Generic Client**.
2. On the identity server: `sudo ./manage.sh app-add wordpress https://www.umu.ac.ug/wp-admin/admin-ajax.php?action=openid-connect-authorize`
3. Enter the `client_id`, the `client_secret`, the `authorization_url`, the `token_url` and the `userinfo_url`,
   and set the identity key to `preferred_username`.

### Grafana (dashboards for research data)
1. On the identity server: `sudo ./manage.sh app-add grafana https://grafana.umu.ac.ug/login/generic_oauth`
2. In `grafana.ini` (or the matching environment variables):
   ```ini
   [auth.generic_oauth]
   enabled = true
   name = University login
   client_id = grafana
   client_secret = <client_secret>
   scopes = openid profile email roles
   auth_url = <authorization_url>
   token_url = <token_url>
   api_url = <userinfo_url>
   login_attribute_path = preferred_username
   role_attribute_path = contains(roles[*], 'staff') && 'Editor' || 'Viewer'
   ```

### Classroom GitLab and Classroom JupyterHub
These have ready-made settings: `sudo ./manage.sh app-config gitlab` (or `jupyterhub`).
See [CONNECTING-APPS.md](CONNECTING-APPS.md).

### Any SAML application
Some university systems (library portals, older learning platforms) only support SAML:
```bash
sudo ./manage.sh app-add-saml <the application's entity ID> <the application's ACS URL>
```
Give the application the **IdP metadata URL** that's printed:
`https://login.umu.ac.ug/realms/university/protocol/saml/descriptor`

---

## Restricting who can use an application (optional)
By default, everyone who can sign in to the university login can use every connected application, and each
application decides what they may do, usually from the `roles` claim. To block whole groups from one
application, for example to make an application staff-only, use the Keycloak admin console:
**university realm → Clients → <application> → Authentication flow overrides**, or a client policy that
requires the `staff` role.

## Troubleshooting
| Symptom | Cause |
|---|---|
| "Invalid parameter: redirect_uri" | The redirect URL in the application differs from the one registered with `app-add`. Remove the application and add it again with the exact URL. |
| "Invalid client credentials" | The client secret is wrong. See it again with `./manage.sh app-info <name>`. |
| The application can't reach the issuer | The application server must be able to reach `https://<KEYCLOAK_HOST>` and trust its certificate. |
| The user has no roles in the application | Make sure the application reads the `roles` claim (it's in the ID token, the access token and userinfo). |
