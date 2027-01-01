# Quiddity

This runs a [Quiddity](https://github.com/quiddity-app/quiddity) node beside
Home Assistant. It holds a full copy of your graph and is always on, so your
phone and your laptop can catch up with each other without ever being awake at
the same time. It has no editor of its own: you work in Quiddity's app on your
devices.

## Connecting your devices

Devices let each other in by ID, and nothing else can connect.

1. Open **Quiddity** in the sidebar. It shows this node's device ID, and below
   it, how the node stands with your other devices: alone, offline, behind or
   synced, and which of the devices it knows are connected now.
2. In Quiddity on a device you already use, open **Devices**, and add that ID.
3. Copy that device's own ID from the same page, and put it in **Allowed
   devices** on this app's Configuration tab. Restart the app.

They connect by themselves from then on, over the internet, so the devices need
not be on your home network. Once one device is in, the graph itself records who
may connect: the allowed list only has to name the first, and can be left empty
after it has joined.

By default this node starts with an empty graph and receives yours from the
first device that connects. That is nearly always right. See **Initial graph**
below for the others.

On your home network, devices also find this node by mDNS and connect to it
directly, with or without the internet. That is why the app uses the host's
network. The sidebar page is still only reachable through Home Assistant.

A device ID is written `qdi_…`, and a mistyped one is refused. Quiddity's app
takes that form from 0.2.0-alpha.2, so update your devices before adding one.

## Removing a device

Remove it on the **Devices** page in Quiddity's app. Once this node has synced
that, it refuses the device, even if its ID is still in **Allowed devices**. To
let it back in, add it again under **Devices**; restarting the app won't. A
removed device keeps the copy of the graph it already has.

## Several graphs

The app can serve more than one graph at once. The **main graph** is the one it
always has. Add each further one under **Extra graphs**, with a name (letters,
digits, `-` and `_`, not `graph`), and restart the app:

```yaml
- name: work
```

Each graph is a device of its own, both here and in Quiddity's app, so connect
them one at a time:

1. Open **Quiddity** in the sidebar, and copy the ID under the graph's name.
2. On your device, open that graph (or make one with **New graph to sync**),
   and add the ID under **Devices**.
3. Add that graph's own device ID from the same page to `allowed_devices` in
   this graph's entry, and restart the app. Once that device has joined, you can
   take it out again.

A device is only let in to the graphs whose lists name it (and those it has
already joined). **Allowed devices** is the main graph's list, and extra graphs
don't inherit it. Taking a graph off **Extra graphs** stops serving it; its
files are kept and still backed up, and adding the name again carries on where
it left off.

## Backups

Home Assistant's backups are **hot**: the app keeps running. Just before one,
the node writes its graph as Markdown into the app's data, and the backup holds
that and not the node's own files, which can't be copied safely while it writes
to them. The Markdown can be read without Quiddity.

The backup also holds `database/graph.quiddity.zst`: a consistent, compressed
copy of the graph's file, taken with SQLite's `VACUUM INTO` while the node runs
(its saves wait for the copy). It is the graph as it is, with its ID, its
history and its files, and it is built the same way each time, so successive
backups differ little. It is private to this app, and may hold keys that make the
node this node, so treat the backup accordingly.

A graph no longer served has no Markdown export, only its copy. Each extra
graph has its own export, in `export/NAME`, and its copy is
`database/graphs/NAME.quiddity.zst`.

A backup does not hold:

- **The device key.** It lives outside the graph's file, so a restored node can
  have a different device ID, which your devices need to be told. It is the
  graph that is restored, not the device.
- **Files in the Markdown export** (images, PDFs and the like). They are in the
  copy of the graph's file.

### Restoring

Your other devices hold the whole graph too, so in the usual case there is
nothing to restore: restore the backup (or start a new app), leave **Initial
graph** on `empty`, add the node's new ID on your devices, and let them sync.

If this node was the **only** copy, or all of them are lost, restore the backup,
then set **Initial graph** to `restore` and restart the app. If the backup holds
the copy of the graph's file, the node takes that: the same graph, with its ID,
its history and its files, which the devices that still have a version of it
can sync with. The device ID may differ. Restore only when no other node is
running this graph, since two that share one would each carry on as the other.

Without the copy (a backup made before it existed), the node builds the graph
from the Markdown export instead. That is a new graph that happens to have your
content, with no shared history with any device that still has the old one, so
syncing the two would show everything twice. Restore that way only when nothing
else has the graph.

Either way, it never replaces a graph that already holds something. With
several graphs, `restore` applies to each in turn, so those that already hold
something are left alone.

## Options

| Option | Meaning |
|---|---|
| `allowed_devices` | The IDs of devices that may connect to the main graph: `qdi_` IDs, or the older 64 hexadecimal digits. Only needed until the first has joined. |
| `extra_graphs` | Graphs to serve besides the main one, each with its `name` and, until its first device has joined, `allowed_devices`. See **Several graphs**. |
| `initial_graph` | What to start each graph with, the first time. `empty` (the default) receives the graph from a device you already have. `new` makes a new graph here, which can't later be merged with another that began separately. `restore` is described above. |
| `log_level` | `error`, `warn` (the default), `info`, `debug` or `trace`. `info` is chatty. |

## Not built yet

- Reading and editing the graph from Home Assistant itself.
- A fixed port: the node finds other devices by mDNS on your home network, and
  otherwise through iroh's relays and holes punched in the network, so it needs
  no port forwarding.
