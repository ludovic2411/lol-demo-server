## `qa` profile: Neon database + Entra ID authentication

The Spring `qa` profile uses a PostgreSQL database hosted on **Neon** and validates tokens issued by **Microsoft Entra ID**.
The `keycloak` profile (legacy configuration) is still available and is not active when `qa` is used.

### Environment variables

No credentials must be committed. All sensitive values are passed through environment variables.

| Variable | Description |
|---|---|
| `NEON_HOST` | Host of the Neon **direct** endpoint (without the `-pooler` suffix) |
| `NEON_DB` | Database name |
| `NEON_USER` | Neon role |
| `NEON_PASSWORD` | Role password |
| `ENTRA_TENANT_ID` | Tenant ID (Entra ID → Overview) |
| `ENTRA_API_CLIENT_ID` | Application (client) ID of the API (`lol-demo-server`) |

PowerShell (current session only):

```powershell
$env:NEON_HOST="..."
$env:NEON_DB="..."
$env:NEON_USER="..."
$env:NEON_PASSWORD="..."
$env:ENTRA_TENANT_ID="..."
$env:ENTRA_API_CLIENT_ID="..."
```

> IntelliJ does not read the terminal's variables: they must be set in
> **Run → Edit Configurations → Environment variables** (for the application **and** for the tests).

### `application-qa.properties`

```properties
# Neon
spring.datasource.url=jdbc:postgresql://${NEON_HOST}/${NEON_DB}?sslmode=require
spring.datasource.username=${NEON_USER}
spring.datasource.password=${NEON_PASSWORD}
spring.datasource.hikari.maximum-pool-size=5
spring.datasource.hikari.connection-timeout=30000
spring.datasource.hikari.max-lifetime=240000
spring.jpa.hibernate.ddl-auto=validate
spring.flyway.enabled=true

# Entra ID
spring.security.oauth2.resourceserver.jwt.issuer-uri=https://login.microsoftonline.com/${ENTRA_TENANT_ID}/v2.0
app.security.audience=${ENTRA_API_CLIENT_ID}
```

Run the application:

```bash
mvn spring-boot:run -Dspring-boot.run.profiles=qa
```

---

## 1. Set up Neon

1. Create an account on [neon.com](https://neon.com) (Free plan) and create a **project**.
2. Choose a **European region** and check that the desired PostgreSQL version is offered.
3. Get the connection details (host, database, role, password).
   - Use the **direct** endpoint, not the `-pooler` one: Flyway uses session-level locks that do not work with transaction-mode pooling.
   - Convert the `postgresql://...` URL provided by Neon into a JDBC URL: `jdbc:postgresql://<host>/<database>?sslmode=require`. Remove `channel_binding=require` if present.
4. Set the `NEON_*` variables (see above).
5. Start the application: Flyway applies the migrations at startup.
6. In the Neon console (**SQL Editor** or **Tables**), check that the tables and data are there.

Notes:

- Neon's compute suspends when idle: the first request after a pause is slower. Hikari's `connection-timeout` is set accordingly.
- For tests that write data, create a dedicated Neon **branch** instead of using the main branch.
- Repository tests (`@DataJpaTest`) must use `@ActiveProfiles("qa")` and `@AutoConfigureTestDatabase(replace = NONE)`, otherwise Spring wires them to an embedded database. The class name must end with `Test` to be picked up by Surefire.

---

## 2. Set up Entra ID

### 2.1 Tenant

On [entra.microsoft.com](https://entra.microsoft.com) (or portal.azure.com → *Microsoft Entra ID*), note the **Tenant ID** and the **primary domain** (`xxx.onmicrosoft.com`) in *Overview*.

### 2.2 Test user

1. **Identity → Users → New user → Create new user**.
2. User name: `<name>@<domain>.onmicrosoft.com`. Note the generated password.
3. First login in a **private window** (via `myaccount.microsoft.com`): the password must be changed and MFA may be required if *Security defaults* are enabled.

### 2.3 Register the API (`lol-demo-server`)

1. **Identity → Applications → App registrations → New registration**.
2. Supported account types: **single tenant**. No redirect URI.
3. Note the **Application (client) ID**: this is `ENTRA_API_CLIENT_ID`.
4. **Expose an API**:
   - set the Application ID URI (`api://<client-id>`);
   - add the `access_as_user` scope (state *Enabled*, with meaningful consent texts).
5. **Manifest**: set `requestedAccessTokenVersion` to `2` (legacy format: `accessTokenAcceptedVersion`). Without it, the token may be v1 with a different issuer and will be rejected.
6. *(Optional)* **App roles**: create roles (for example `ADMIN`, `USER`) for "Users/Groups", then assign them in **Enterprise applications → lol-demo-server → Users and groups**. They show up in the token's `roles` claim.

### 2.4 Register the client (`client-demo`)

1. New registration, single tenant, named `client-demo`.
2. **Authentication**:
   - **Mobile and desktop applications** platform with the redirect URI `https://oauth.pstmn.io/v1/callback` (Postman, system browser);
   - to use Postman's built-in window, also add `https://oauth.pstmn.io/v1/browser-callback`;
   - for Angular, later add the **Single-page application** platform with `http://localhost:4200`;
   - *Settings* tab: **Allow public client flows = Yes**.
3. **API permissions → Add a permission → My APIs → `lol-demo-server` → `access_as_user`** (delegated).
4. Click **Grant admin consent for the directory** and check that the *Status* column shows "Granted".

### 2.5 API-side security

- The Keycloak Spring Security configuration is annotated `@Profile("keycloak")`, the Entra ID one `@Profile("qa")`.
- The API validates the **issuer** (`iss`), the **audience** (`aud` = the API's client ID) and the signature (public keys fetched through the `issuer-uri`).
- A CORS origin must be declared for the Angular client (`http://localhost:4200`).

---

## 3. Get an Entra ID token with Postman

1. Create a request to the API (for example `GET http://localhost:8080/<endpoint>`). Do **not** call the `/authorize` URL directly: it only returns the HTML login page.
2. **Authorization** tab → Type **OAuth 2.0** → **Configure New Token**:

| Field | Value |
|---|---|
| Grant Type | Authorization Code (With PKCE) |
| Callback URL | `https://oauth.pstmn.io/v1/callback` (*Authorize using browser* checked) |
| Auth URL | `https://login.microsoftonline.com/<tenant-id>/oauth2/v2.0/authorize` |
| Access Token URL | `https://login.microsoftonline.com/<tenant-id>/oauth2/v2.0/token` |
| Client ID | Client ID of `client-demo` |
| Client Secret | *(empty)* |
| Code Challenge Method | SHA-256 |
| Scope | `api://<api-client-id>/access_as_user` |
| Client Authentication | **Send client credentials in body** |

3. *(To choose the user)* In **Advanced → Auth Request**, add the parameter `prompt` = `select_account` (or `login`), and optionally `login_hint` = user name.
4. Click **Get New Access Token**, sign in with the test user, then **Use Token** and **Send**.

### Check the token

Decode the token on [jwt.ms](https://jwt.ms) and check:

| Claim | Expected value |
|---|---|
| `ver` | `2.0` |
| `iss` | `https://login.microsoftonline.com/<tenant-id>/v2.0` |
| `aud` | Client ID of the API |
| `scp` | `access_as_user` |
| `roles` | Assigned app roles (if configured) |
| `preferred_username` | The user you signed in with |

Negative tests to run: with no token, with a tampered token and with a wrong audience, the API must answer **401**.

### Common errors

| Error | Likely cause |
|---|---|
| `AADSTS50011` | The redirect URI does not exactly match the registered one |
| `AADSTS7000218` | Public client flows are not enabled on `client-demo` |
| `AADSTS900144` (missing `client_id`) | *Client Authentication* is set to "Basic Auth header" instead of "Send client credentials in body" |
| `AADSTS65001` | Admin consent has not been granted |
| 401 from the API | `iss` or `aud` differs from the configuration (v1 token, wrong `ENTRA_API_CLIENT_ID`, wrong tenant) |
| `UnknownHostException: ${NEON_HOST}` | The environment variable is not passed to the JVM (see the IntelliJ note) |
