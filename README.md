# DiceCloud, self-hosted

A fork of [ThaumRystra/DiceCloud](https://github.com/ThaumRystra/DiceCloud) and [faultoverload/DiceCloud](https://github.com/faultoverload/DiceCloud), the character
sheet behind [dicecloud.com](https://dicecloud.com), packaged to run on your own server with
Docker.

For what DiceCloud is, and for developing it with Meteor, see the
[upstream README](https://github.com/ThaumRystra/DiceCloud#readme). This page covers running
the containers.

## What you run

| Service | Image | Purpose |
| --- | --- | --- |
| `dicecloud-db` | `mongo:7` | The database |
| `dicecloud` | `build` | The app, on port 3000 |
| `dicecloud-library-sync` | `build` | Copies the community libraries from dicecloud.com and keeps them up to date |

Optionally you can use the images that github built. They are not tested. To do so edit the docker-compose.yml from
```yaml
    build:
      context: .
```
to
```yaml
    image: ghcr.io/dukrat/dicecloud-mf:master
```
and
```yaml
    build:
      context: ./docker/library-sync
```
to
```yaml
    image: ghcr.io/dukrat/dicecloud-mf-libs:master
```

## Quick start

You need Docker with the compose plugin, and a [dicecloud.com](https://dicecloud.com)
account for copying the community libraries.

**1. Pull the repo:**

```bash
git clone http://github.com/dukrat/dicecloud-faultoverload
```

**2. Create `.env`** next to it, with a database password of your own. Use letters and
digits only, because it becomes part of a URL (`openssl rand -hex 24` makes one):

```bash
MONGO_PASSWORD=change-me-to-a-long-random-string
ROOT_URL=http://localhost:3000
```

`ROOT_URL` is the address people will type to reach the app.

**3. Create `library-sync.yml`** with your dicecloud.com login. Do this before starting:
if the file is missing, Docker creates a folder with that name instead.

```yaml
source:
  username: your-dicecloud-username
  password: your-dicecloud-password

# "all", or a list of library and collection ids
libraries: all

schedule:
  interval: 7d
```

The container reads this file as user id 1000, so it has to be readable by that user
(`chmod 644 library-sync.yml` if in doubt).

**4. Start everything:**

```bash
docker compose up -d
docker compose ps
```

The app is ready when `docker compose ps` shows `dicecloud` as `healthy`. The library sync
starts after that.

**5. Open <http://localhost:3000>** and register an account.

**6. Subscribe to libraries.** Follow the first sync with
`docker compose logs -f dicecloud-library-sync`; it ends with a line starting `done:`.
Copying a library does not subscribe anyone to it: open **Community Libraries** in the
app (`/community-libraries`) and subscribe to what you want.

To run without the community libraries, leave out the `dicecloud-library-sync` service and
skip step 4.

## Settings

Environment of the `dicecloud` service:

| Variable | Needed | Meaning |
| --- | --- | --- |
| `ROOT_URL` | yes | The address users reach the app at, such as `https://dice.example.com` |
| `PORT` | yes | The port the app listens on inside the container. Without it the app picks a random one. |
| `MONGO_URL` | yes | The database |
| `METEOR_SETTINGS` | yes | JSON settings, see below |
| `MAIL_URL` | no | `smtp://user:password@host:port`. Without it the app cannot send verification or password reset emails. |
| `DEFAULT_LIBRARY_COLLECTIONS` | no | Collection ids, comma separated, that new users are subscribed to |
| `DEFAULT_LIBRARIES` | no | Library ids, comma separated, that new users are subscribed to. A collection id here is ignored without an error. |

Keys inside `METEOR_SETTINGS`, under `public`:

| Key | Meaning |
| --- | --- |
| `disablePatreon: true` | Turns off the Patreon tiers: every user can create libraries and has no limit on characters or tabletops. Without it, users get 5 characters and cannot create libraries. |
| `disallowCreatureApiImport: true` | Turns off importing a character from another DiceCloud instance |

The database only reads `MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD` the
first time it starts with an empty `data/db`. Changing `MONGO_PASSWORD` later does not
change the password in the database.

Settings of the library sync are in its own [README](docker/library-sync/README.md).

## Community libraries

A new instance has no libraries, and DiceCloud has no way to export them. The
`dicecloud-library-sync` container reads them from dicecloud.com with your account and
writes them into your database. With `schedule.interval` it stays running and picks up
changes each interval.

```bash
docker compose logs -f dicecloud-library-sync                      # watch a sync
docker compose run --rm dicecloud-library-sync --once              # sync now
docker compose run --rm dicecloud-library-sync --once --dry-run    # show what would change
```

What it copies, how updates work, and what it deliberately leaves alone are described in
[docker/library-sync/README.md](docker/library-sync/README.md).

## Day to day

```bash
docker compose logs -f dicecloud      # app log
docker compose pull                   # fetch newer images
docker compose up -d                  # apply them
docker compose down                   # stop; the database stays in ./data, uploads in their volumes
```

In the app log, `fatal: not a git repository` at startup is noise from the image, not an error.

### Backup and restore

Everything except uploaded files is in the database.

```bash
# backup
docker compose exec -T dicecloud-db sh -c 'mongodump --quiet -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --db meteor --archive --gzip' > dicecloud-backup.archive.gz

# restore, replacing what is in the database
docker compose stop dicecloud dicecloud-library-sync
docker compose exec -T dicecloud-db sh -c 'mongorestore --quiet -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --drop --archive --gzip' < dicecloud-backup.archive.gz
docker compose start dicecloud dicecloud-library-sync
```

### Uploaded files

Images that users upload and archived characters are files, not database records. The
compose file keeps them in two Docker volumes, `user-images` and `archived-characters`, so
they survive updates.

- They are volumes rather than folders next to the compose file because the app runs as a
  non-root user (id 1001) and cannot write to a folder that Docker creates.
- `docker compose down -v` deletes them. Plain `down` does not.

```bash
# backup
docker compose exec -T dicecloud tar -C /app/programs/server/assets/app -czf - userImages archiveCreatures > dicecloud-uploads.tar.gz

# restore
docker compose exec -T dicecloud tar -C /app/programs/server/assets/app -xzf - < dicecloud-uploads.tar.gz
```

### Behind a reverse proxy

Set `ROOT_URL` to the public address, and proxy to port 3000 of the `dicecloud` container.
The app talks to the browser over a websocket, so the proxy has to pass websocket
connections through. If the proxy reaches the container over a Docker network, the `ports`
entry can go.

Anyone who can reach the app can register an account.

## What this fork changes

Everything else is upstream's `master` branch.

- **Library sync**, the sidecar described above.

## License

[GPL-3.0](License.md), as upstream.
