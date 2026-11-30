# Joining a SAML federation / eduGAIN

*Classroom Identity -- packaged by Robert Bakyayita*

eduGAIN connects the national research-and-education federations of many countries. A service
joins eduGAIN **through its national federation**, which is usually run by the national research and
education network (NREN). Examples: DFN-AAI (Germany), SURFconext (Netherlands), RENATER (France),
SWAMID (Sweden), UK federation (United Kingdom). In Uganda and other countries, ask your NREN
which federation applies to you.

## Two ways to connect
| | When to use | `SAML_IDP_METADATA_URL` |
|---|---|---|
| **A. Federation hub (proxy)** | Your federation runs a central gateway (e.g. SURFconext). This is the simplest option, and gives access to every institution behind the hub. | The hub's IdP metadata URL |
| **B. A single home university IdP** | Only your own institution's users need to sign in | Your university IdP's metadata URL (e.g. Shibboleth, ADFS or Entra) |

Full eduGAIN discovery (choosing between thousands of institutions directly) requires an extra
discovery service. Most universities use option A instead.

## Step by step
1. **Set the metadata URL** in `/opt/classroom-identity/.env`:
   ```
   SAML_IDP_METADATA_URL=https://<your federation or IdP>/metadata.xml
   SAML_IDP_NAME=University account (eduGAIN)
   ```
   Then run `sudo ./manage.sh apply`. A button with that name appears on the sign-in page.
2. **Export this service's metadata:** `sudo ./manage.sh federation-metadata`
   This saves `federation/sp-metadata.xml` and prints the Entity ID and metadata URL.
3. **Register the service** with your federation operator (usually through a web form or by email). Provide:
   - the **Entity ID** and **metadata URL** from step 2
   - the attributes requested: **eduPersonPrincipalName** (required), **mail**, **givenName**, **sn**, **eduPersonAffiliation**
   - the entity category **REFEDS Research & Scholarship (R&S)**. Most IdPs then release these attributes automatically.
   - organisation details, a technical contact and a privacy statement (federations require one)
4. When the federation confirms, **test with a real account**. Sign in at
   `https://<KEYCLOAK_HOST>/realms/university/account`, then run `sudo ./manage.sh list-users`.

## What users get
| From the home IdP | In Classroom Identity |
|---|---|
| eduPersonPrincipalName (e.g. `s.nakato@umu.ac.ug`) | the username (stable and unique) |
| mail, givenName, sn | email, first and last name (updated at every sign-in) |
| eduPersonAffiliation = student | role **student** |
| eduPersonAffiliation = faculty | role **lecturer** |
| eduPersonAffiliation = staff / employee | role **staff** |

## Signing out
When someone signs out, their session ends at Classroom Identity **and in every connected application**.
By default the home university is **not** contacted, because many federation IdPs don't support single
logout, and a failed logout there shows an error page. Users should close the browser on shared computers.
If your federation supports SAML single logout, set `SAML_SINGLE_LOGOUT=true` in `.env` and run `./manage.sh apply`.

## Security built in
- SAML responses **must be signed** by the IdP. Forged or modified responses are rejected (tested).
- The IdP's signing certificate is taken from its metadata, and rechecked from the metadata URL when keys change.
- Authentication requests from this service are signed.
