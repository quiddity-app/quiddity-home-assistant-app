# shellcheck shell=bash
# Where each graph the app serves is kept, for the scripts that source this.
#
# The main graph is where the app's only graph has always been. Each of
# `extra_graphs` has a directory of its own, whose name is what the node calls it.

readonly MAIN_GRAPH_NAME=graph

# The names of the graphs in the configuration, the main one first. Options saved
# before there could be several have no `extra_graphs`, which has no length.
graph_names() {
  local i count name seen=" ${MAIN_GRAPH_NAME} "
  echo "${MAIN_GRAPH_NAME}"
  count=$(bashio::config 'extra_graphs | length')
  for ((i = 0; i < count; i++)); do
    name=$(bashio::config "extra_graphs[${i}].name")
    if [[ "${seen}" != *" ${name} "* ]]; then
      seen+="${name} "
      echo "${name}"
    fi
  done
}

# The devices that may connect to the graph called $1. Each graph has a list of
# its own, so that a device let in to one is not thereby let in to the others:
# the main graph's is `allowed_devices`, and an extra graph's is in its entry.
graph_allowed() {
  # bashio says `null` for a list that has been left out.
  graph_list "$1" | sed '/^null$/d'
}

# The list itself, as bashio gives it.
graph_list() {
  local i count
  if [[ "$1" == "${MAIN_GRAPH_NAME}" ]]; then
    bashio::config 'allowed_devices'
    return
  fi
  count=$(bashio::config 'extra_graphs | length')
  for ((i = 0; i < count; i++)); do
    if [[ "$(bashio::config "extra_graphs[${i}].name")" == "$1" ]]; then
      bashio::config "extra_graphs[${i}].allowed_devices"
      # bashio ends its output without a newline, and two entries of one name
      # would otherwise run together.
      echo
    fi
  done
}

# Whether any other device is in the graph called $1, which then lets it in
# without its being listed in the configuration. The node must not be serving.
graph_joined() {
  quiddity-node --graph "$(graph_dir "$1")" devices | grep -v '(this device)' > /dev/null
}

# What to call the graph called $1 in the log, where "the graph graph" won't do.
graph_label() {
  if [[ "$1" == "${MAIN_GRAPH_NAME}" ]]; then
    echo main
  else
    echo "$1"
  fi
}

# The directory of the graph called $1.
graph_dir() {
  if [[ "$1" == "${MAIN_GRAPH_NAME}" ]]; then
    echo /data/graph
  else
    echo "/data/graphs/$1"
  fi
}

# Where a backup holds the copy of the file of the graph called $1.
graph_copy() {
  if [[ "$1" == "${MAIN_GRAPH_NAME}" ]]; then
    echo /data/database/graph.quiddity.zst
  else
    echo "/data/database/graphs/$1.quiddity.zst"
  fi
}
