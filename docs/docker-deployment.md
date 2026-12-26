## Deploying with Docker

We provide pre-built Docker images that can be used to run Sessy on your own server.

If you don't need to change the source code, and just want the out-of-the-box Sessy experience, this can be a great way to get started.

You'll find the latest version of Sessy's Docker image at `ghcr.io/marckohlbrugge/sessy:main`.
To run it you'll need three things: a machine that runs Docker; a mounted volume (so that your database is stored somewhere that is kept around between restarts); and some environment variables for configuration.

### Mounting a storage volume

The standard Sessy setup keeps all of its storage inside the path `/rails/storage`.
By default Docker containers don't persist storage between runs, so you'll want to mount a persistent volume into that location.

The simplest way to do this is with the `--volume` flag with `docker run`. For example:

```sh
docker run --volume sessy:/rails/storage ghcr.io/marckohlbrugge/sessy:main
```

That will create a named volume (called `sessy`) and mount it into the correct path.
Docker will manage where that volume is actually stored on your server.

You can also specify the data location yourself, mount a network drive, and more.
Check the Docker documentation to find out more about what's available.

### Configuring with environment variables

To configure your Sessy installation, you can use environment variables.
Many of these are optional, but at a minimum you'll want to configure your secret key.

#### Secret Key Base

Various features inside Sessy rely on cryptography to work.
To set this up, you need to provide a secret value that will be used as the basis of those secrets.
This value can be anything, but it should be unguessable, and specific to your instance.

You can generate a random key with:

```sh
openssl rand -hex 64
```

Once you have one, set it in the `SECRET_KEY_BASE` environment variable:

```sh
docker run --environment SECRET_KEY_BASE=abcdefabcdef ...
```

#### SSL

By default, Sessy assumes it's running behind an SSL-terminating proxy and enforces HTTPS.

If you're running Sessy behind a reverse proxy that handles SSL (like Cloudflare, nginx, or Caddy), you don't need to change anything.

If you aren't using SSL at all (for example, if you want to run it locally on your laptop) then you should specify `DISABLE_SSL=true`:

```sh
docker run --publish 80:80 --environment DISABLE_SSL=true ...
```

#### HTTP Basic Auth

Sessy can be protected with HTTP Basic Authentication. This is recommended for production deployments to prevent unauthorized access to your email data.

Set the `HTTP_AUTH_USERNAME` and `HTTP_AUTH_PASSWORD` environment variables:

```sh
docker run \
  --environment HTTP_AUTH_USERNAME=admin \
  --environment HTTP_AUTH_PASSWORD=your-secure-password \
  ...
```

When both variables are set, Sessy will require authentication to access the dashboard. Webhook endpoints remain accessible without authentication so AWS SES can deliver events.

If either variable is missing, the dashboard is open to anyone who can reach it, and Sessy displays a security warning banner. To disable this warning (for example, if you're using a different authentication method), set:

```sh
docker run --environment DISABLE_AUTH_WARNING=true ...
```

`/mcp` uses API keys, not these variables. If the install was ever open, review the API keys page and revoke keys you don't recognise.

#### Update checks

Self-hosted installs periodically check GitHub's public API for newer commits on `main` and show a banner when your image is at least one day behind. The check runs at most once per day (cached) when someone loads the dashboard HTML, and only phones GitHub — not Sessy's servers. If the dashboard is open without HTTP Basic Auth, any visitor who can load a page may trigger the check.

Your image's git revision is baked in at build time. Cache entries are scoped to that revision, so pulling a newer image starts a fresh check. To turn the banner off:

```sh
docker run --environment DISABLE_UPDATE_CHECKS=true ...
```

#### Database

By default, Sessy uses SQLite and stores its database in the mounted storage volume. This is the simplest setup and works great for most use cases.

If you'd prefer to use PostgreSQL, set the `DATABASE_URL` environment variable:

```sh
docker run --environment DATABASE_URL=postgres://user:pass@host/sessy ...
```

Sessy will automatically detect PostgreSQL from the URL and configure itself accordingly.

#### Background jobs

Sessy's background jobs (deleting data past its retention period, recurring cleanup) run inside the web process, so one container is a complete install.
If you would rather run jobs in a container of their own, set `SOLID_QUEUE_IN_PUMA=false` on the web container and start a second container from the same image with the command `./bin/jobs`.

## Example

Here's an example of a `docker-compose.yml` that you could use to run Sessy via `docker compose up`:

```yaml
services:
  web:
    image: ghcr.io/marckohlbrugge/sessy:main
    restart: unless-stopped
    ports:
      - "80:80"
    environment:
      - SECRET_KEY_BASE=${SECRET_KEY_BASE:?generate one with openssl rand -hex 64}
      - HTTP_AUTH_USERNAME=admin
      - HTTP_AUTH_PASSWORD=your-secure-password
      - DISABLE_SSL=true
    volumes:
      - sessy:/rails/storage

volumes:
  sessy:
```

For production with SSL handled by a reverse proxy:

```yaml
services:
  web:
    image: ghcr.io/marckohlbrugge/sessy:main
    restart: unless-stopped
    ports:
      - "80:80"
    environment:
      - SECRET_KEY_BASE=${SECRET_KEY_BASE:?generate one with openssl rand -hex 64}
      - HTTP_AUTH_USERNAME=admin
      - HTTP_AUTH_PASSWORD=your-secure-password
    volumes:
      - sessy:/rails/storage

volumes:
  sessy:
```

## Hosted edition (maintainer)

The same Dockerfile builds the hosted edition, which layers the `saas/` engine via `Gemfile.saas`:

```bash
docker build --build-arg BUNDLE_GEMFILE=Gemfile.saas -t sessy-saas .
```

The build arg is promoted to a runtime `ENV`, so the container boots with the engine loaded — no extra runtime configuration needed. The default build (no arg) produces the open-source image with the `saas/` engine stripped out entirely; that is what `ghcr.io/marckohlbrugge/sessy` ships.

For the Kamal-managed hosted instance, add the build arg to the (gitignored) `config/deploy.saas.yml`:

```yaml
builder:
  args:
    BUNDLE_GEMFILE: Gemfile.saas
```

### Hosted environment variables

The hosted edition adds multi-tenant signup, magic-code auth, and transactional email. Set these on the hosted deploy (via Kamal secrets / `env.clear`):

| Variable | Purpose |
| --- | --- |
| `MAILER_FROM_ADDRESS` | From address for magic-code and welcome emails (e.g. `Sessy <hello@sessy.do>`). Its address is also shown as the support contact on the paused-account page. |
| `APP_HOST` | Public host for links in emails (e.g. `app.sessy.do`). |
| `ADMIN_EMAIL` | Operator address that gets an FYI for each new signup (accounts are approved automatically), linking to the admin page where the account can be suspended. Also the Reply-To on the setup nudge email, so stalled users who reply reach you. Unset means no signup notifications and no Reply-To. |
| `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` | SES sending credentials (or use a host IAM role). Delivery uses SESv2 in production. |
| `MISSION_CONTROL_USERNAME` / `MISSION_CONTROL_PASSWORD` | Operator credentials for `/jobs`. In hosted mode `/jobs` is locked with unguessable credentials if these are unset — set them before you need the dashboard. |

Magic codes and welcome emails require a **verified SES sending identity** for `MAILER_FROM_ADDRESS`. In development the sign-in code is shown on the code-entry page (and an `X-Magic-Code` header), so no mail setup is needed locally.

Retire `HTTP_AUTH_USERNAME` / `HTTP_AUTH_PASSWORD` from the hosted env only after cutover — magic-code auth replaces them, and the hosted app ignores them.
