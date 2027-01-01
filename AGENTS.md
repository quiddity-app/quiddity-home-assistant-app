# Working on the Quiddity Home Assistant app

Notes for anyone (person or agent) changing this repository. It is a Home
Assistant app (what used to be called an add-on) that runs a
[Quiddity](https://github.com/quiddity-app/quiddity) node. Quiddity's own
[AGENTS.md](https://github.com/quiddity-app/quiddity/blob/main/AGENTS.md) says
how we work there, and the same applies here.

## Git

- **One commit per pull request**, each building and passing on its own;
  a change that depends on another is stacked on it. Fix-ups are squashed into
  the commit they fix.
- **Rebase, never merge**, and rebase-merge PRs. Fetch `main` immediately before
  rebasing, and push with `--force-with-lease`.
- Commit messages say why, not just what, in plain prose.

## Writing

British English, in code, comments, docs and commit messages. Comments explain
what isn't obvious from the code.

## What is where

- `quiddity/` is the app, and the only thing Home Assistant reads: `config.yaml`
  (its manifest), `Dockerfile`, `rootfs/` (copied into the image) and the pages
  the Supervisor shows (`DOCS.md`, `README.md`, `CHANGELOG.md`, `translations/`).
- `scripts/smoke-test.sh` runs the image against a stand-in for the Supervisor,
  and `scripts/check-version.sh` checks the version and changelog.
- `.github/workflows/build.yml` runs that on ARM, and on main publishes the
  images for each architecture, when a change to the app reaches main or when it
  is run by hand there; `pre-commit.yml` runs the hooks.
- `.devcontainer.json` and `.vscode/` are for running the app in a real
  Supervisor.

## Things that aren't obvious

- **The app has versions of its own, `YYYY.MMDD.N`**: the date, and a count
  from 0 of the releases that day. **Every version has an entry in
  `CHANGELOG.md`**, at the top, naming the Quiddity release it holds. A change
  to what ships (`config.yaml`, `rootfs/`, the Dockerfile or
  `packslip-verify.mjs`) needs a new version, because **a tag is never reused**:
  the build skips a version that is already published, so the change would never
  reach anyone, while `config.yaml` would, ahead of the image it describes.
  `scripts/check-version.sh` fails CI on either. Docs, translations and icons
  need no release, and neither does a base image bump (the `BUILD_FROM` line),
  which Renovate merges by itself and which reaches users with the next one.
- **The node is built from a Quiddity release's tag** (`QUIDDITY_VERSION`, with
  the commit it points to in `QUIDDITY_REF`, so that a tag that moves fails the
  build). Renovate moves the two, but can't write a changelog entry (its
  post-upgrade tasks only run self-hosted), so its pull request fails until
  someone adds the version and the entry to it.
  It is the release's musl archive (`quiddity-node-<version>-<arch>-unknown-linux-musl.tar.gz`,
  static, so it runs on Alpine; the glibc archives wouldn't), downloaded in a
  `fetch` stage of the Dockerfile and checked there with `packslip-verify.mjs`
  against the release's signed `packslip.sigstore.json`: the signer must be
  Quiddity's `release.yml` on a tag, the tag the release's and the archive's
  digest the signed one. The signed statement also names the commit the release
  was built from, and the build requires that to be `QUIDDITY_REF`, so the pin
  covers the binary and not just the tag's name. It also checks that the node
  says it is that version. `gh attestation verify` would need a token, which
  neither the builder action (it has no secrets input, only `build-args`, which
  end up in the image's history) nor a plain `docker build` has.
  `packslip-verify.mjs` is jdx/packslip's, unmodified, from the commit its
  `v1.11.4` points to (`e0340e0`); it uses only Node's own modules and makes no
  requests. Update it by copying a reviewed newer one. **A release that predates
  the musl builds has no such archive**, so the app can only be moved to one that
  has.
- **Versions have no suffixes or fourth number**, because Home Assistant can't
  order them all. It compares versions with AwesomeVersion, and `0.1.0-alpha.2.1`
  is neither older nor newer than `0.1.0-alpha.4`, so an app on one was never
  offered an update. `YYYY.MMDD.N` also orders after every Quiddity version the app
  was released under before it had its own.
- **Backups are hot, and hold an export, not the graph's files.** The graph is a
  SQLite file and the blobs another database, and a copy taken mid-write can be
  torn. So `backup_pre` (`quiddity-backup-pre`) sends the node SIGUSR1, which
  makes `serve --export` write Markdown to `/data/export`, and `backup_exclude`
  leaves `graph/` out. The hook knows the export is done when the directory's
  inode changes, since the node builds it beside and renames it over. It waits
  until the node is 30 seconds old, because SIGUSR1 kills it before the handler
  is installed. A cold backup of the live files is the alternative, and
  loses nothing but takes the app down; the export loses the identity and the
  files (below).
- **What the export loses is deliberate or Quiddity's to fix.** The identity is
  in `graph.quiddity`, so a restore has a new one, which also means it can't
  duplicate one. The export from `serve` has no `assets/` (the CLI's `export`
  does), so files come back only by syncing; `serve --export` writing them is
  the change to make in Quiddity. Restoring by import makes a graph unrelated
  to any device's copy (graph IDs aren't built), so `initial_graph: restore` is
  only for when nothing else has the graph, and the docs say so.
- **Everything the node keeps is in `/data`**, including its identity: the graph's
  own in `graph/graph.quiddity`, and the device key in `config/`, which the
  Dockerfile's `QUIDDITY_CONFIG_DIR` points the node at. Without that the node
  used `$HOME/.config/quiddity`, inside the container, and every restart made a
  new key and so a new device ID: a graph made since the key was kept apart
  derives its endpoint key from it. A backup leaves both out, so restoring never
  gives two nodes one identity. The key's absence beside a graph can't be made an
  error, since it is how an app from before this change starts, so the init
  script warns instead.
- **The node stops only on SIGINT, and a stop sends SIGTERM to everything.** So
  the node is started with SIGTERM ignored (an ignored signal survives `exec`)
  and the run script's trap forwards an interrupt, then exits 0, because a
  requested stop isn't a failure and `finish` halts the app on one. Without the
  ignore, the node died of the same SIGTERM, unsaved.
- **`restore` only replaces a graph with no entities.** A restored backup has no
  graph, so the app usually starts, makes an empty one, and only then can be
  asked to restore. "Empty" is the entity count of an export of it: "lists no
  devices" looked the same and wasn't, because a save records a device one save
  late. The empty file is kept as `graph.quiddity.empty`.
- **The main graph is `/data/graph` and the extra ones `/data/graphs/NAME`**
  (`usr/share/quiddity/graphs.sh`), all served by one node. The main one stays
  where it was, so an upgrade moves nothing. Every `--allow` is `NAME=ID`, since
  a bare ID is let in to every graph. The node refuses all the graphs if one has
  nobody who may connect, or if `--allow` names one it isn't serving, so the run
  script leaves such a graph out, grants and all. The node exports to
  `--export DIR` when it serves one graph and `DIR/NAME` when it serves several,
  and won't replace a directory that isn't an export, so the backup hook clears
  `/data/export` first, and an extra graph served alone is told
  `/data/export/NAME`.
- **The graph starts blank** unless `initial_graph` says otherwise: the node is a
  replica for devices that already hold the graph. A blank replica can't be
  written to before it has joined, which is why it can't be imported into.
- **No `image` means building on the device**, which now only downloads the
  node, so it is cheap. Remove `image`
  from `config.yaml` to test the Dockerfile through a local repository; don't
  commit that.
- **bashio's `config` output has no trailing newline**, so `while read` drops the
  last value. Use `mapfile`. The smoke test found this.
- **The ingress page is static, apart from the sync status**, which the node
  reports itself. It is written at start, because the node's store allows one
  process at a time, so nothing else can ask who is connected. `serve
  --debug-http` answers on loopback, which the Supervisor can't reach, so the ingress `httpd` runs `cgi-bin/status` as a
  CGI and fetches it from inside the container, and the page polls that. A node
  that isn't serving has nothing listening, and the page says it isn't running.
- **The app is on the host's network** (`host_network`), because mDNS from its
  own network stops there: Home Assistant's multicast plugin only repeats the
  home network's inwards, and is being removed. So nothing may assume a port is
  free. The Supervisor chooses the ingress port (`ingress_port: 0`), the run
  script picks the node's status port and leaves it in
  `/run/quiddity-status-port`, and iroh and mDNS take care of their own. The
  page listens on the address the Supervisor reaches the host at and answers
  only the Supervisor (`172.30.32.2`). The status port is open to anything else
  on the host, which can read who is connected but change nothing.
- Scripts under `rootfs` run under bashio and have no extension, so the
  pre-commit hook for shellcheck matches them by path.

## Testing

Nothing here is Rust, so the test is the image, run the way Home Assistant runs
it (`scripts/smoke-test.sh`, `mise run test`). `bashio::config` asks the
Supervisor for the options and doesn't read `/data/options.json`, so the test
stands in for the Supervisor: the image's own `httpd` serves the one answer
bashio asks for, and `SUPERVISOR_API` could point it anywhere else. It runs
the app on the host's network, as Home Assistant does, with a network of the
stand-in's own addresses. It starts
the app with nobody allowed, with a device allowed and takes a backup, and
restores one. Add a scenario there when you add behaviour.

For the real Supervisor, the repository has the devcontainer that Home
Assistant's own example uses (`.devcontainer.json`, and tasks in `.vscode/`):
open it in VS Code, run **Start Home Assistant**, and install the app from the
local apps.

CI runs the test on an ARM runner, since that is what the app is hosted on, and
publishes both architectures from main. amd64 is built there, but not run.
**`test` is a required check, so it runs on every pull request**: don't put a
`paths` filter on `pull_request` in `build.yml`, or a pull request that touches
other files will wait for it for ever. (The push is filtered, since all it does
is publish.) The cost is a compile on pull requests that don't need one.

The first publish makes **private** packages, which Home Assistant can't pull
(it says `denied`, with a 403 and then a 401). There are three: the one `image`
in `config.yaml` names, which is the multi-arch image and holds everything, and
an `aarch64-` and an `amd64-` one that it is assembled from. **Make the one
`image` names public**, once, in the organisation's package settings; the others
can stay private. Making only an `aarch64-` package public looks like progress,
since the error changes from 403 to 401, but it fixes nothing. Nothing a workflow
can do changes any of this.

## Checking

`mise run check` lints, builds and runs the image, and runs the hooks, which are
what CI runs (`mise run build` alone compiles the node, slowly the first time).
Pre-commit's zizmor needs the GitHub API: in a sandbox without it, it fails
without auditing anything. CI runs it.
