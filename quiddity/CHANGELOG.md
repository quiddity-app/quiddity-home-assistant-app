# Changelog

From `2026.12.0` the app has versions of its own. Since `2026.1226.0` they are
`YYYY.MMDD.N`: the date, and a count of the releases that day, starting from 0.
Each entry says which
[Quiddity release](https://github.com/quiddity-app/quiddity/releases) the node is.

Before that, an app's version was the Quiddity release it was built from. An
older version with no entry below, such as `0.1.0-alpha.3`, was a new Quiddity
release and nothing else.

## 2027.0101.1

- [Quiddity 0.2.0-alpha.4](https://github.com/quiddity-app/quiddity/releases/tag/v0.2.0-alpha.4).
- The app now uses the host's network, so devices on your home network can find
  this node and connect to it directly, even with the internet down. Before, its
  mDNS announcements never left Home Assistant.

## 2027.0101.0

- [Quiddity 0.2.0-alpha.4](https://github.com/quiddity-app/quiddity/releases/tag/v0.2.0-alpha.4).
- **Allowed devices** no longer has to be filled in, or even present, for any
  graph. A new graph still needs it to let in its first device. After that the
  graph records who may connect, and the sidebar says so.

## 2026.1231.0

- [Quiddity 0.2.0-alpha.4](https://github.com/quiddity-app/quiddity/releases/tag/v0.2.0-alpha.4).
- A device removed from a graph now stays out. This node refuses it even if it
  is still in **Allowed devices**, until you add it again under **Devices** in
  Quiddity's app. Update your devices too: older ones don't all honour a removal.

## 2026.1226.0

- [Quiddity 0.2.0-alpha.2](https://github.com/quiddity-app/quiddity/releases/tag/v0.2.0-alpha.2).
- The app can serve several graphs at once: add the extra ones under **Extra
  graphs**. Each has its own device ID, shown in the sidebar, and its own list
  of allowed devices. The graph you already have, and its list, are unchanged.
- Device IDs are now written `qdi_…`, with a checksum that catches a mistyped
  one. This node's ID is the same device as before, so nothing needs pairing
  again. IDs saved in the old form still work. To add a `qdi_` ID in Quiddity's
  app, that device needs 0.2.0-alpha.2 too.

## 2026.12.0

- Quiddity 0.2.0-alpha.1, as before. Only the app's version number has changed.

## 0.2.0-alpha.1

- [Quiddity 0.2.0-alpha.1](https://github.com/quiddity-app/quiddity/releases/tag/v0.2.0-alpha.1).

## 0.1.0

- [Quiddity 0.1.0](https://github.com/quiddity-app/quiddity/releases/tag/v0.1.0).

## 0.1.0-beta.2

- [Quiddity 0.1.0-beta.2](https://github.com/quiddity-app/quiddity/releases/tag/v0.1.0-beta.2).

## 0.1.0-beta.1

- [Quiddity 0.1.0-beta.1](https://github.com/quiddity-app/quiddity/releases/tag/v0.1.0-beta.1).

## 0.1.0-alpha.10

- The node is downloaded from the Quiddity release rather than compiled while
  the app is built, so installing on a Raspberry Pi no longer needs to compile
  it. It is checked against the release's signed manifest first.

## 0.1.0-alpha.5

- The sidebar page shows how the node is syncing: its state, and which of the
  devices it lists are connected.

## 0.1.0-alpha.4

- The node's device key is kept in `/data/config`, so it survives a restart.
  Before, it was in the container's own filesystem, and each restart made a new
  key and so a new device ID, which broke sync until the new one was added on
  your other devices. **This update does that one last time**: add the device ID
  the app shows after it, and it stays the same from then on. It is not in
  backups, as before.
- The app warns when it finds a graph but no device key, since the device ID
  has then changed.

Versions with a fourth number, below, were revisions of a release. Home Assistant
can't tell that they are older than the next release, so an app on one is never
offered an update: reinstall it (back it up first) to move on.

## 0.1.0-alpha.2.2

- `initial_graph: restore` restores the graph from the backup's copy of its
  file when there is one, keeping its ID and history, and from the Markdown
  export otherwise.

## 0.1.0-alpha.2.1

- A backup now holds a compressed copy of the graph's file as well as the
  Markdown export, for restoring this node as it was after a disaster.

## 0.1.0-alpha.2

- First version, built from Quiddity v0.1.0-alpha.2.
