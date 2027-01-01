#!/usr/bin/env bash
# Runs the app's image the way Home Assistant does, against a stand-in for the
# Supervisor, and checks what a person relies on: the sidebar page shows the
# device ID, a stop is clean, a backup's copy of the graph opens, and either the
# copy or the export can be restored.
#
# Usage: scripts/smoke-test.sh IMAGE
#
# The stand-in is the image's own httpd serving the answers that bashio asks the
# Supervisor for, the app's options and information. There is no other way to run
# bashio without one, since `bashio::config` doesn't read /data/options.json.
#
# The app is on the host's network, so the stand-in has the Supervisor's address
# on a network of its own, and the test needs 172.30.32.0/23 to be unused.
set -euo pipefail

image=${1:?usage: smoke-test.sh IMAGE}
run=$$
network="quiddity-test-$run"
# Where Home Assistant's network puts the host and the Supervisor.
gateway=172.30.32.1
supervisor=172.30.32.2
ingress_port=8099
declare -a volumes=()
declare -a containers=()

cleanup() {
  docker rm --force "${containers[@]}" > /dev/null 2>&1 || true
  docker volume rm --force "${volumes[@]}" > /dev/null 2>&1 || true
  docker network rm "${network}" > /dev/null 2>&1 || true
  rm -rf "${scratch:-}"
}
trap cleanup EXIT
scratch=$(mktemp -d)

fail() {
  echo "FAIL: $*" >&2
  for container in "${containers[@]}"; do
    echo "--- logs of ${container}" >&2
    docker logs "${container}" >&2 2>&1 || true
  done
  exit 1
}

docker network create --subnet 172.30.32.0/23 --gateway "${gateway}" "${network}" > /dev/null

# The Supervisor, answering for the app's options: `options '{"log_level": ...}'`.
mkdir -p "${scratch}/www/addons/self/options"
printf '{"result": "ok", "data": {"slug": "self", "ip_address": "%s", "ingress_port": %s}}\n' \
  "${gateway}" "${ingress_port}" > "${scratch}/www/addons/self/info"
docker run --detach --name "supervisor-${run}" --network "${network}" \
  --ip "${supervisor}" --volume "${scratch}/www:/www:ro" \
  --entrypoint httpd "${image}" -f -p 80 -h /www > /dev/null
containers+=("supervisor-${run}")

options() {
  printf '{"result": "ok", "data": %s}\n' "$1" > "${scratch}/www/addons/self/options/config"
}

volume() {
  local name="quiddity-test-$run-$1"
  docker volume create "${name}" > /dev/null
  volumes+=("${name}")
  echo "${name}"
}

start() {
  local name=$1 data=$2
  docker run --detach --name "${name}" --network host \
    --add-host "supervisor:${supervisor}" --env SUPERVISOR_TOKEN=test --volume "${data}:/data" "${image}" > /dev/null
  containers+=("${name}")
}

# Whether a container has logged a line. The log is read whole first: grep -q
# stops reading at the first match, and docker logs then fails, which pipefail
# would count against the match.
logged() {
  local logs
  logs=$(docker logs "$1" 2>&1)
  grep -q -- "$2" <<< "${logs}"
}

wait_for() {
  local name=$1 pattern=$2
  for _ in $(seq 1 60); do
    if logged "${name}" "${pattern}"; then
      return 0
    fi
    sleep 1
  done
  fail "${name} never logged '${pattern}'"
}

# Stops the app, as Home Assistant does, and checks it went quietly.
stop() {
  local name=$1
  docker stop --time 30 "${name}" > /dev/null
  if logged "${name}" "stopped with status"; then
    fail "${name} didn't stop cleanly"
  fi
}

# Asks for something of the sidebar page's as the Supervisor does. Only one app
# runs at a time, so there is no choosing which. The page's service starts
# beside the node's, so it may not be listening yet.
ingress() {
  local path=$1
  for _ in $(seq 1 10); do
    # Plain HTTP, as the Supervisor's own is, on a network only this test uses.
    docker exec "supervisor-${run}" wget --quiet --output-document=- "http://${gateway}:${ingress_port}/${path}" && return 0 # NOSONAR
    sleep 1
  done
  return 1
}

page() {
  ingress ""
}

# What the page's status script gives: the node's own answer, or an error when
# it isn't serving. Either way, JSON that says which.
status() {
  ingress cgi-bin/status
}

# A device that may connect. Any valid ID will do: nothing connects.
peer=$(docker run --rm --entrypoint quiddity-node "${image}" --graph /tmp/peer init --blank)

# Another, allowed to connect to an extra graph only.
other=$(docker run --rm --entrypoint quiddity-node "${image}" --graph /tmp/other init --blank)

echo "== Nobody is allowed yet: the node waits and the page shows its ID"
options '{"allowed_devices": [], "initial_graph": "empty", "log_level": "warn"}'
data=$(volume waiting)
start waiting "${data}"
wait_for waiting "No device is allowed to connect to the main graph yet"
id=$(docker logs waiting 2>&1 | sed -n "s/.*device ID is \(qdi_[0-9A-Za-z]\{49\}\).*/\1/p")
[[ -n "${id}" ]] || fail "no device ID in the log"
page | grep -q "${id}" || fail "the page doesn't show ${id}"
page | grep -q 'class="state"' || fail "the page has no sync status"
status | grep -q '"error"' || fail "a node that isn't serving reported a status"
# On the host's network, only the Supervisor may ask, and only at its gateway.
# Plain HTTP again, and on one line for the marker that says so.
if docker run --rm --network "${network}" --entrypoint wget "${image}" -q -O /dev/null "http://${gateway}:${ingress_port}/" 2> /dev/null; then # NOSONAR
  fail "the page answered something other than the Supervisor"
fi
# A refusal looks the same from outside as not listening, so see what is. The
# port is 8099, which /proc writes in hexadecimal, as it does the gateway.
listening=$(docker run --rm --network host --entrypoint sh "${image}" -c \
  'awk '\''$4 == "0A" && $2 ~ /:1FA3$/ { print $2 }'\'' /proc/net/tcp*')
[[ "${listening}" == "01201EAC:1FA3" ]] || fail "the page is listening on '${listening}'"
docker exec waiting quiddity-backup-pre || fail "a backup of a node that isn't serving failed"
stop waiting

echo "== A device is allowed: the node serves, and a backup exports the graph"
options "{\"allowed_devices\": [\"${peer}\"], \"initial_graph\": \"empty\", \"log_level\": \"warn\"}"
data=$(volume serving)
# A graph that has something in it, which the app finds and doesn't recreate.
mkdir -p "${scratch}/markdown/entities"
printf 'title:: Hello\n\n- A block\n' > "${scratch}/markdown/entities/Hello.md"
docker run --rm --volume "${data}:/data" --volume "${scratch}/markdown:/markdown:ro" \
  --entrypoint sh "${image}" -c \
  'quiddity-node --graph /data/graph init > /dev/null && quiddity-node --graph /data/graph import /markdown > /dev/null'
# The graph's own ID, to see that a restore from the copy is the same graph.
graph_id=$(docker run --rm --volume "${data}:/data" --entrypoint quiddity-node "${image}" \
  --graph /data/graph identify)
[[ -n "${graph_id}" ]] || fail "the graph has no ID"
start serving "${data}"
wait_for serving "^serving "
# The node binds its status port just after it says it is serving.
for _ in $(seq 1 10); do
  status | grep -q '"state"' && break
  sleep 1
done
status | grep -q '"state"' || fail "a serving node gave no sync state"
docker exec serving quiddity-backup-pre || fail "the backup hook failed"
docker exec serving test -f /data/export/entities/Hello.md || fail "the export has no Hello.md"
# The copy of the graph's file: private, no half-made leftovers, and a graph that
# opens, with what was imported in it. It is read in the running app, where the
# node is still serving, as a restore would find it.
docker exec serving sh -c '
  set -e
  copy=/data/database/graph.quiddity.zst
  test -s "${copy}"
  test "$(stat -c %a "${copy}")" = 600
  test -z "$(ls /data/database | grep "\.part$" || true)"
  mkdir /tmp/copy
  zstd --quiet --decompress --stdout "${copy}" > /tmp/copy/graph.quiddity
  quiddity-node --graph /tmp/copy/graph.quiddity export /tmp/copy/out > /dev/null
  grep -rq "A block" /tmp/copy/out
' || fail "the backup has no usable copy of the graph's file"
stop serving
# Home Assistant restarts the app on the same /data, in a new container. The node's
# key must be in /data, or each restart gives it a new device ID.
id=$(docker logs serving 2>&1 | sed -n "s/.*device ID is \(qdi_[0-9A-Za-z]\{49\}\).*/\1/p")
[[ -n "${id}" ]] || fail "no device ID in the log"
docker run --rm --volume "${data}:/data" --entrypoint test "${image}" -f /data/config/device.key \
  || fail "the device key isn't in /data"
start restarted "${data}"
wait_for restarted "^serving "
logged restarted "no device key" && fail "restarted without its device key"
logged restarted "device ID is ${id}" || fail "the device ID changed with a restart"
stop restarted

echo "== A second graph is added: the first is as it was, and both are served and backed up"
options "{\"allowed_devices\": [\"${peer}\"], \"extra_graphs\": [{\"name\": \"work\", \"allowed_devices\": [\"${other}\"]}], \"initial_graph\": \"empty\", \"log_level\": \"warn\"}"
start several "${data}"
wait_for several "^serving graph "
wait_for several "^serving work "
logged several "device ID is ${id}" || fail "the main graph's device ID changed with a second graph"
work_id=$(docker logs several 2>&1 | sed -n "s/.*device ID for the work graph is \(qdi_[0-9A-Za-z]\{49\}\).*/\1/p")
[[ -n "${work_id}" && "${work_id}" != "${id}" ]] || fail "the second graph has no device ID of its own"
page | grep -q "data-device=\"${work_id}\"" || fail "the page doesn't show the second graph"
for _ in $(seq 1 10); do
  status | grep -q "${work_id}" && break
  sleep 1
done
status | grep -q "${id}" || fail "no sync state for the main graph"
status | grep -q "${work_id}" || fail "no sync state for the second graph"
# Each graph lets in its own devices, and no others: every --allow names a graph.
docker exec several sh -c '
  pid=$(pgrep -x quiddity-node) && tr "\0" "\n" < "/proc/${pid}/cmdline" > /tmp/args \
    && test "$(grep -cx -- --allow /tmp/args)" = 2 \
    && grep -qx "graph=$1" /tmp/args \
    && grep -qx "work=$2" /tmp/args
' sh "${peer}" "${other}" || fail "a graph lets in another graph's devices"
# Twice, since the second replaces what the first made.
docker exec several quiddity-backup-pre || fail "the backup hook failed with two graphs"
docker exec several quiddity-backup-pre || fail "the second backup hook failed with two graphs"
docker exec several sh -c '
  test -f /data/export/graph/entities/Hello.md \
    && test -f /data/export/work/quiddity.json \
    && test -s /data/database/graph.quiddity.zst \
    && test -s /data/database/graphs/work.quiddity.zst
' || fail "the backup doesn't hold both graphs"
# A blank graph has no ID of its own yet, but the copy has the graph's slot, and
# so the same device ID.
docker exec several sh -c '
  zstd -qdc /data/database/graphs/work.quiddity.zst > /tmp/work.quiddity \
    && test "$(quiddity-node --graph /tmp/work.quiddity id 2> /dev/null)" = "$1"
' sh "${work_id}" || fail "the second graph's copy isn't of the second graph"
mkdir -p "${scratch}/several"
docker cp "several:/data/database" "${scratch}/several/database"
docker cp "several:/data/export" "${scratch}/several/export"
stop several
# Back to one graph, over an export laid out for two.
options "{\"allowed_devices\": [\"${peer}\"], \"extra_graphs\": [], \"initial_graph\": \"empty\", \"log_level\": \"warn\"}"
start one "${data}"
wait_for one "^serving "
docker exec one quiddity-backup-pre || fail "the backup hook failed after removing a graph"
docker exec one test -f /data/export/entities/Hello.md || fail "the export has no Hello.md"
docker exec one test -s /data/database/graphs/work.quiddity.zst || fail "the removed graph isn't backed up"
stop one

echo "== Restoring both graphs"
both=$(volume both)
docker run --rm --volume "${both}:/data" --volume "${scratch}/several:/backup:ro" \
  --entrypoint sh "${image}" -c 'cp -a /backup/database /backup/export /data/'
options "{\"allowed_devices\": [\"${peer}\"], \"extra_graphs\": [{\"name\": \"work\", \"allowed_devices\": [\"${other}\"]}], \"initial_graph\": \"restore\", \"log_level\": \"warn\"}"
start both "${both}"
wait_for both "^serving work "
logged both "Restored the main graph from the copy" || fail "didn't restore the main graph"
logged both "Restored the work graph from the copy" || fail "didn't restore the second graph"
stop both

echo "== Nobody is allowed, and a new graph has no devices: the others are still served"
options '{"allowed_devices": [], "extra_graphs": [{"name": "new", "allowed_devices": []}], "initial_graph": "empty", "log_level": "warn"}'
joined=$(volume joined)
docker run --rm --volume "${joined}:/data" --entrypoint sh "${image}" -c \
  'quiddity-node --graph /data/graph init > /dev/null && quiddity-node --graph /data/graph allow "$1"' \
  sh "${peer}" > /dev/null
start unjoined "${joined}"
wait_for unjoined "No device is allowed to connect to the new graph yet"
wait_for unjoined "^serving "
stop unjoined

echo "== The lists are left out altogether: a joined graph is served, a new one isn't"
options '{"extra_graphs": [{"name": "new"}], "initial_graph": "empty", "log_level": "warn"}'
start unlisted "${joined}"
wait_for unlisted "No device is allowed to connect to the new graph yet"
wait_for unlisted "^serving "
logged unlisted "connect to the main graph yet" && fail "a joined graph needed a list"
page | grep -q "none needed" || fail "the page asks for a device that isn't needed"
page | grep -q "null" && fail "a missing list was read as a device"
stop unlisted

echo "== Nothing is served: a backup still copies every graph, served before or not"
options '{"allowed_devices": [], "extra_graphs": [], "initial_graph": "empty", "log_level": "warn"}'
parked=$(volume parked)
# The main graph is a placeholder with nothing in it, beside a copy from before,
# as after a restore that hasn't been asked for yet.
docker run --rm --volume "${parked}:/data" --volume "${scratch}/markdown:/markdown:ro" \
  --entrypoint sh "${image}" -c \
  'quiddity-node --graph /data/graph init --blank > /dev/null \
    && quiddity-node --graph /data/graphs/work init > /dev/null \
    && quiddity-node --graph /data/graphs/work import /markdown > /dev/null \
    && mkdir /data/database && echo earlier > /data/database/graph.quiddity.zst'
start parked "${parked}"
wait_for parked "No device is allowed to connect to the main graph yet"
docker exec parked quiddity-backup-pre || fail "the backup hook failed with nothing serving"
docker exec parked sh -c '
  set -e
  grep -qx earlier /data/database/graph.quiddity.zst
  mkdir /tmp/copy
  zstd --quiet --decompress --stdout /data/database/graphs/work.quiddity.zst > /tmp/copy/graph.quiddity
  quiddity-node --graph /tmp/copy/graph.quiddity export /tmp/copy/out > /dev/null
  grep -rq "A block" /tmp/copy/out
' || fail "the backup lost a graph that isn't served, or replaced a copy with a placeholder"
stop parked

echo "== Restoring: only the export is in the backup, and the app has already started"
mkdir -p "${scratch}/backup"
docker cp "serving:/data/export/." "${scratch}/backup"
restored=$(volume restored)
docker run --rm --volume "${restored}:/data" --volume "${scratch}/backup:/backup:ro" \
  --entrypoint sh "${image}" -c 'mkdir /data/export && cp -r /backup/. /data/export'
# Home Assistant starts the restored app as it was configured, making an empty graph.
options "{\"allowed_devices\": [\"${peer}\"], \"initial_graph\": \"empty\", \"log_level\": \"warn\"}"
start empty "${restored}"
wait_for empty "^serving "
stop empty
options "{\"allowed_devices\": [\"${peer}\"], \"initial_graph\": \"restore\", \"log_level\": \"warn\"}"
start restored "${restored}"
wait_for restored "^serving "
logged restored "Restoring the main graph" || fail "didn't say it restored"
stop restored
# Asked again, it doesn't restore over a graph that has something in it.
start again "${restored}"
wait_for again "^serving "
logged again "not restoring over it" || fail "restored over a graph"
stop again
# What was backed up is in the graph, not only in the export that was restored.
docker run --rm --volume "${restored}:/data" --entrypoint sh "${image}" -c \
  'quiddity-node --graph /data/graph export /tmp/check > /dev/null && grep -rq "A block" /tmp/check' \
  || fail "the restored graph doesn't have what was backed up"

echo "== Restoring from the copy of the graph's file: it is the same graph"
mkdir -p "${scratch}/database"
docker cp "serving:/data/database/." "${scratch}/database"
copied=$(volume copied)
docker run --rm --volume "${copied}:/data" --volume "${scratch}/database:/database:ro" \
  --entrypoint sh "${image}" -c 'mkdir /data/database && cp -a /database/. /data/database'
options "{\"allowed_devices\": [\"${peer}\"], \"initial_graph\": \"empty\", \"log_level\": \"warn\"}"
start blank "${copied}"
wait_for blank "^serving "
stop blank
options "{\"allowed_devices\": [\"${peer}\"], \"initial_graph\": \"restore\", \"log_level\": \"warn\"}"
start copied "${copied}"
wait_for copied "^serving "
logged copied "Restored the main graph from the copy" || fail "didn't say it restored the copy"
stop copied
docker run --rm --volume "${copied}:/data" --entrypoint sh "${image}" -c \
  'test "$(quiddity-node --graph /data/graph identify)" = "$1" \
    && quiddity-node --graph /data/graph export /tmp/check > /dev/null && grep -rq "A block" /tmp/check' \
  sh "${graph_id}" || fail "the graph restored from the copy isn't the one that was backed up"

echo "passed"
