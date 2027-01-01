#!/usr/bin/with-contenv bashio
# shellcheck shell=bash
# Makes each graph the first time, and the page that Home Assistant shows for
# them in the sidebar, every time.

# shellcheck source=/dev/null
source /usr/share/quiddity/graphs.sh

# Puts the backup's copy of the graph's file ($1) in the graph's directory ($2),
# and says whether it opens. The copy is the graph as it was, with its ID and its
# history, so the devices that still have it can sync with it. It is unpacked
# beside where it goes and renamed, and the owner alone can read it, as the node
# makes it.
unpack_copy() {
  local copy=$1 graph=$2
  [[ -f "${copy}" ]] || return 1
  mkdir -p "${graph}"
  (
    umask 077
    zstd --quiet --decompress --force -o "${graph}/graph.quiddity.part" "${copy}"
  ) || return 1
  if ! quiddity-node --graph "${graph}/graph.quiddity.part" export /tmp/check > /dev/null; then
    rm -rf "${graph}/graph.quiddity.part" /tmp/check
    return 1
  fi
  rm -rf /tmp/check
  mv "${graph}/graph.quiddity.part" "${graph}/graph.quiddity"
}

# The directory of the backup's Markdown export of the graph called $1, if it has
# one. It is /data/export itself when the node served only the main graph, and a
# directory of the graph's name inside it otherwise.
export_of() {
  if [[ "$1" == "${MAIN_GRAPH_NAME}" && -f /data/export/quiddity.json ]]; then
    echo /data/export
  elif [[ -f "/data/export/$1/quiddity.json" ]]; then
    echo "/data/export/$1"
  fi
}

# Makes the graph called $1 if there isn't one, or restores it if asked to.
set_up() {
  local name=$1 label graph copy exported create="" entities
  label=$(graph_label "${name}")
  graph=$(graph_dir "${name}")
  copy=$(graph_copy "${name}")
  exported=$(export_of "${name}")
  if [[ ! -f "${graph}/graph.quiddity" ]]; then
    create=${initial}
  elif [[ "${initial}" == restore ]]; then
    # A restored backup has no graph, so the app has usually started and made an
    # empty one before anyone could ask for this. That is safe to replace, and
    # nothing with anything in it is.
    entities=$(quiddity-node --graph "${graph}" export /tmp/check | sed -n 's/^exported \([0-9]*\) entities.*/\1/p')
    rm -rf /tmp/check
    if [[ "${entities}" != 0 ]]; then
      bashio::log.info "The ${label} graph already has something in it, so not restoring over it"
    elif [[ -f "${copy}" || -n "${exported}" ]]; then
      mv "${graph}/graph.quiddity" "${graph}/graph.quiddity.empty"
      create=restore
    fi
  fi

  if [[ "${create}" == restore && ! -f "${copy}" && -z "${exported}" ]]; then
    bashio::log.warning "There is nothing from a backup to restore the ${label} graph from, so starting it empty"
    create=empty
  fi

  if [[ -z "${create}" ]]; then
    existing=true
    return
  fi
  mkdir -p "${graph}"
  case "${create}" in
    restore)
      if unpack_copy "${copy}" "${graph}"; then
        bashio::log.info "Restored the ${label} graph from the copy in the backup"
        bashio::log.warning "Restore only when no other node is running this graph"
        bashio::log.warning "The device ID may have changed, so check it on your devices"
      elif [[ -n "${exported}" ]]; then
        bashio::log.info "Restoring the ${label} graph from the export in the backup"
        bashio::log.warning "This node has a new device ID, so add it again on your devices"
        quiddity-node --graph "${graph}" init > /dev/null
        quiddity-node --graph "${graph}" import "${exported}"
      else
        bashio::log.warning "The backup's copy of the ${label} graph won't open, and it has no export, so starting empty"
        quiddity-node --graph "${graph}" init --blank > /dev/null
      fi
      ;;
    new)
      bashio::log.info "Creating a new ${label} graph"
      quiddity-node --graph "${graph}" init > /dev/null
      ;;
    *)
      # A blank replica has nothing of its own to conflict with the graph it
      # will be sent. It must join one by syncing before anything is written to it.
      bashio::log.info "Creating an empty ${label} graph, to receive one from your other devices"
      quiddity-node --graph "${graph}" init --blank > /dev/null
      ;;
  esac
}

initial=$(bashio::config 'initial_graph')
mapfile -t names < <(graph_names)
# Whether any graph was here before this start.
existing=false
for name in "${names[@]}"; do
  set_up "${name}"
done

# The device ID comes from a key kept apart from the graph, in /data/config. A
# graph with no key beside it gets a new one, and so a new device ID, which the
# devices that had the old one won't recognise. That is what every restart used
# to do, before the key was kept in /data, so say so rather than let sync fail
# without a reason. (A graph just made or restored has said its own piece.)
if [[ "${existing}" == true && ! -f "${QUIDDITY_CONFIG_DIR:-/data/config}/device.key" ]]; then
  bashio::log.warning "There is a graph but no device key, so this node has a new device ID"
  bashio::log.warning "Add it again on your devices, and it will stay the same from now on"
fi

# Each graph has a device ID of its own, and the page shows them all. An ID is
# letters, digits and `_`, and a name is checked by the configuration, so neither
# needs escaping in HTML.
graphs=""
for name in "${names[@]}"; do
  device_id=$(quiddity-node --graph "$(graph_dir "${name}")" id)
  title="This node's device ID"
  if [[ "${name}" == "${MAIN_GRAPH_NAME}" ]]; then
    bashio::log.info "This node's device ID is ${device_id}"
    ((${#names[@]} > 1)) && title="Main graph"
  else
    bashio::log.info "The device ID for the ${name} graph is ${device_id}"
    title="${name}"
  fi
  graphs+="<section data-device=\"${device_id}\"><h2>${title}</h2>"
  graphs+="<code class=\"id\">${device_id}</code><button type=\"button\">Copy</button>"
  graphs+="<p><span class=\"state\">Checking…</span> <span class=\"meaning\"></span></p>"
  graphs+="<ul></ul><h3>Allowed devices</h3><ul>"
  mapfile -t devices < <(graph_allowed "${name}")
  allowed=""
  for device in "${devices[@]}"; do
    [[ -n "${device}" ]] && allowed+="<li><code>${device}</code></li>"
  done
  if [[ -z "${allowed}" ]]; then
    if graph_joined "${name}"; then
      allowed="<li class=\"none\">None listed, and none needed: the graph knows its devices.</li>"
    else
      allowed="<li class=\"none\">None yet. Add one in the app's configuration.</li>"
    fi
  fi
  graphs+="${allowed}</ul></section>"
done

mkdir -p /var/www
sed -e "s|@GRAPHS@|${graphs}|" \
    /usr/share/quiddity/index.html > /var/www/index.html
