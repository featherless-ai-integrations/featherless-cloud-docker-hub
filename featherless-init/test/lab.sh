#!/usr/bin/env bash
# Runs featherless-init from a Docker image mount in each base image, the way an
# instance Pod mounts it, and checks the instance command, the SSH side and the tools.
#
#   test/lab.sh [image...]        defaults to a matrix of common base images; "template" runs
#                                 a template image behind the init
#
# Needs Docker 28+ (image mounts) and network access for package installs.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
arch=$(docker info --format '{{.Architecture}}' | sed 's/x86_64/amd64/;s/aarch64/arm64/')
bundle=featherless-init:lab-$arch
images=("$@")
[ ${#images[@]} -gt 0 ] || images=(ubuntu:24.04 debian:trixie-slim rockylinux/rockylinux:9 fedora:42 alpine:3.22 opensuse/leap:15.6 python:3.12-slim)

docker build -q --platform "linux/$arch" --build-arg "BASE_IMAGE=$(. "$root/versions.env" && echo "$FEATHERLESS_INIT_BASE")" -f "$root/docker-image/featherless-init/Dockerfile" -t "$bundle" "$root" >/dev/null || exit 1
cli_version=$(docker run --rm --platform "linux/$arch" --entrypoint /cli/featherless-cloud "$bundle" --version)
work=$(mktemp -d)
trap 'rm -rf "$work"; docker rm -f fl-init-client >/dev/null 2>&1' EXIT
ssh-keygen -q -t ed25519 -N '' -C lab -f "$work/id_ed25519"
mkdir "$work/keys" && cp "$work/id_ed25519.pub" "$work/keys/authorized_keys" && chmod 0755 "$work/keys" && chmod 0444 "$work/keys/authorized_keys"
# The instance's autoTmux set to ssh-only; the platform's Secret holds the same file.
touch "$work/keys/tmux" && chmod 0444 "$work/keys/tmux"
# The tools' commands as the platform mounts them, copied from the API's tool
# definitions (featherless-gpu-cloud, packages/api/src/lib/instanceTools.ts).
mkdir "$work/tools"
cat >"$work/tools/featherless-cli.install" <<'TOOL'
command -v featherless-cloud >/dev/null 2>&1 && exit 0
mkdir -p /usr/local/bin \
  && cp /run/featherless/init/cli/featherless-cloud /usr/local/bin/featherless-cloud.new \
  && mv -f /usr/local/bin/featherless-cloud.new /usr/local/bin/featherless-cloud
TOOL
echo 'featherless-pip-install jupyterlab' >"$work/tools/jupyterlab.install"
cat >"$work/tools/jupyterlab.run" <<'TOOL'
cd /workspace 2>/dev/null || cd
exec jupyter-lab --ip=0.0.0.0 --port=8888 --ServerApp.port_retries=0 --no-browser --allow-root --ServerApp.trust_xheaders=True
TOOL
mkdir "$work/cli-only" && cp "$work/tools/featherless-cli.install" "$work/cli-only/"
# A runner check: a tool whose install always fails must hold back no other.
mkdir "$work/runner"
printf 'echo broken >&2\nexit 3\n' >"$work/runner/a-broken.install"
echo 'touch /tmp/b-installed' >"$work/runner/b-quick.install"
printf 'echo $$ >> /tmp/b-runs\nexec sleep 1000\n' >"$work/runner/b-quick.run"
chmod -R a+rX "$work/tools" "$work/cli-only" "$work/runner"
tools="-v $work/tools:/run/featherless/tools:ro -e FEATHERLESS_TOOLS_DIR=/run/featherless/tools -e JUPYTER_TOKEN=lab-token"

# A stand-in for the template images' login banner, with the same once-only guard.
cat >"$work/banner.sh" <<'BANNER'
[ "${FEATHERLESS_BANNER_SHOWN:-}" = 1 ] && return 0
FEATHERLESS_BANNER_SHOWN=1
export FEATHERLESS_BANNER_SHOWN
echo LAB-BANNER
BANNER

docker network create fl-init-lab >/dev/null 2>&1
docker rm -f fl-init-client >/dev/null 2>&1
docker run -d --name fl-init-client --network fl-init-lab -v "$work:/lab:ro" alpine:3.22 sleep infinity >/dev/null
docker exec fl-init-client sh -c 'apk add -q openssh-client curl >/dev/null && install -m 0600 /lab/id_ed25519 /root/id && head -c 1048576 /dev/urandom > /tmp/blob'
opts="-i /root/id -p 22 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes"
on() { local host=$1; shift; docker exec fl-init-client ssh $opts "root@$host" "$@"; }
tty_session() { docker exec -e TERM="${3:-xterm-256color}" fl-init-client sh -c "{ sleep 4; printf '%s' \"\$0\"; sleep 2; } | timeout 20 ssh -tt $opts root@$1 2>&1 | tr -d '\r'" "$2"; }
failed=0
check() { if [ "$2" = ok ]; then printf '  ok    %s\n' "$1"; else printf '  FAIL  %s: %s\n' "$1" "$2"; failed=1; fi; }
# HTTP status of JupyterLab's API path $2 on host $1, with the lab token unless $3 is "none".
jupyter() {
  local auth=(-H "Authorization: token lab-token")
  [ "${3:-}" = none ] && auth=()
  docker exec fl-init-client curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" ${4:+-X "$4"} "http://$1:8888$2"
}
# Waits for JupyterLab, then checks its token, a kernel and its restart.
jupyter_lab() {
  local host=$1 started pid
  started=$(date +%s)
  until [ "$(jupyter "$host" /api/status)" = 200 ]; do
    [ $(($(date +%s) - started)) -lt 300 ] || break
    sleep 2
  done
  if [ "$(jupyter "$host" /api/status)" != 200 ]; then
    check "JupyterLab serves" "not after 300 s; log: $(docker exec "$host" tail -3 /run/featherless/state/tools/jupyterlab.log | tr '\n' ' ')"
    return
  fi
  check "JupyterLab serves on 8888 after $(($(date +%s) - started)) s, from $(docker exec "$host" sh -c 'readlink -f "$(command -v jupyter-lab)"')" ok
  [ "$(jupyter "$host" /api/kernels none)" = 403 ] && check "JupyterLab refuses a request without the token" ok \
    || check "JupyterLab without token" "$(jupyter "$host" /api/kernels none)"
  [ "$(jupyter "$host" /api/kernels '' POST)" = 201 ] && check "a kernel starts with the token" ok \
    || check "kernel" "$(jupyter "$host" /api/kernels '' POST)"
  pid=$(docker exec "$host" sh -c 'for p in /proc/[0-9]*; do tr "\0" " " <$p/cmdline 2>/dev/null | grep -q "^[^ ]*python[^ ]* [^ ]*jupyter-lab " && echo ${p#/proc/}; done' | head -1)
  docker exec "$host" kill "$pid"
  sleep 12
  [ "$(jupyter "$host" /api/status)" = 200 ] && check "JupyterLab comes back after it is killed" ok || check "JupyterLab restart" "down 12 s after kill"
}

# A template image behind the init, as a bootstrap 2 template instance runs: its ENTRYPOINT and
# CMD, `tini -- sleep infinity`, after `featherless-init --`. Built on Ubuntu, since the ROCm bases are amd64 only and huge.
template_lab() {
  local host=fl-init-template image=featherless-template:lab-$arch
  echo "== template image on ubuntu:24.04 ($arch)"
  docker build -q --platform "linux/$arch" --build-arg BASE_IMAGE=ubuntu:24.04 -f "$root/docker-image/rocm-pytorch/Dockerfile" -t "$image" "$root" >/dev/null \
    || { check "template image builds" "docker build failed"; return; }
  docker rm -f "$host" >/dev/null 2>&1
  docker run -d --name "$host" --network fl-init-lab --platform "linux/$arch" \
    --mount "type=image,source=$bundle,target=/run/featherless/init" \
    -v "$work/keys:/run/featherless/ssh:ro" \
    --mount type=tmpfs,destination=/workspace,tmpfs-size=1073741824 \
    -e FEATHERLESS_STORAGE_JSON='[{"name":"Container disk","capacityGiB":20,"mountPath":"/"},{"name":"Network volume","capacityGiB":1,"mountPath":"/workspace"}]' \
    -e FEATHERLESS_AUTHORIZED_KEYS_PATH=/run/featherless/ssh/authorized_keys -e FEATHERLESS_SSH_TMUX_PATH=/run/featherless/ssh/tmux \
    $tools --entrypoint /run/featherless/init/featherless-init "$image" \
    -- /usr/bin/tini -- sleep infinity >/dev/null

  local started
  started=$(date +%s)
  until on "$host" true >/dev/null 2>&1; do
    [ $(($(date +%s) - started)) -lt 120 ] || break
    sleep 2
  done
  if ! on "$host" true >/dev/null 2>&1; then
    check "SSH ready" "not after 120 s; init.log: $(docker exec "$host" tail -3 /run/featherless/state/init.log | tr '\n' ' ')"
    docker rm -f "$host" >/dev/null
    return
  fi
  check "SSH ready after $(($(date +%s) - started)) s" ok

  sleep 5
  local listeners
  # sshd retitles its listener "sshd: <command line> [listener] ...".
  listeners=$(docker exec "$host" sh -c 'for p in /proc/[0-9]*; do tr "\0" " " <$p/cmdline 2>/dev/null; echo; done | grep "\[listener\]"')
  case $listeners in
    *$'\n'*) false ;;
    "sshd: /usr/sbin/sshd -D -e -f /run/featherless/state/sshd_config [listener]"*) true ;;
    *) false ;;
  esac \
    && check "only the init's sshd serves port 22; the template image starts none" ok \
    || check "sshd processes" "$(echo "$listeners" | tr '\n' ';')"

  tty_session "$host" $'\002d' >/dev/null
  local sessions server banner storage
  sessions=$(on "$host" 'tmux ls -F "#{session_name}"' 2>&1)
  [ "$sessions" = default ] && check "interactive login starts tmux session \"default\"" ok || check "auto tmux" "$sessions"
  server=$(on "$host" 'readlink /proc/$(tmux display-message -p -t default "#{pid}")/exe')
  [ "$server" = /run/featherless/init/bin/tmux ] && check "the bundled tmux runs the session, not the image's" ok || check "bundled tmux" "${server:-none}"
  banner=$(on "$host" 'tmux capture-pane -p -t default -S -100 | grep -c "GPU CLOUD"')
  [ "$banner" = 1 ] && check "the banner shows once" ok || check "banner count" "${banner:-none}"
  local missing
  missing=$(on "$host" 'for tool in nvtop rsync btop htop uv git; do command -v $tool >/dev/null || printf "%s " $tool; done')
  [ -z "$missing" ] && check "the image's tools are on the login PATH" ok || check "tools" "missing $missing"

  # SSH sessions drop variables whose values hold quotes, so this reads the
  # storage list the way an exec terminal does. The container disk sits on the
  # Docker host's disk, so its percentage is that disk's.
  docker exec "$host" sh -c 'head -c 268435456 /dev/zero > /workspace/blob'
  storage=$(docker exec -t -e NO_COLOR=1 "$host" bash -ic '. /run/featherless/init/banner' 2>/dev/null \
    | tr -d '\r' | grep -E '^(Container disk|Network volume) ' | tr -s ' ')
  printf '%s\n' "$storage" | grep -Eq '^Container disk 20 GiB [0-9]+% /$' \
    && printf '%s\n' "$storage" | grep -qx 'Network volume 1 GiB 25% /workspace' \
    && check "the banner shows each storage's size with the usage df reports" ok \
    || check "banner storage" "$(echo "$storage" | tr '\n' ';')"

  jupyter_lab "$host"

  [ "$(docker inspect -f '{{.State.Running}}' "$host")" = true ] && check "the container stays up with nothing but SSH to serve" ok \
    || check "container" "exited $(docker inspect -f '{{.State.ExitCode}}' "$host"): $(docker logs "$host" 2>&1 | tail -2 | tr '\n' ' ')"

  # tini passes SIGTERM to the sleep; as PID 1 the sleep would ignore it until the kill.
  local stopping code
  stopping=$(date +%s)
  docker stop -t 30 "$host" >/dev/null
  code=$(docker inspect -f '{{.State.ExitCode}}' "$host")
  [ "$code" = 143 ] && [ $(($(date +%s) - stopping)) -lt 10 ] && check "SIGTERM stops the container at once" ok \
    || check "SIGTERM" "exit code $code after $(($(date +%s) - stopping)) s"
  docker rm -f "$host" >/dev/null
}

for image in "${images[@]}"; do
  if [ "$image" = template ]; then
    template_lab
    continue
  fi
  host=fl-init-$(echo "$image" | tr -c 'a-z0-9\n' '-' | sed 's/-*$//')
  docker rm -f "$host" >/dev/null 2>&1
  echo "== $image ($arch)"
  docker run -d --name "$host" --network fl-init-lab --platform "linux/$arch" \
    --mount "type=image,source=$bundle,target=/run/featherless/init" \
    -v "$work/keys:/run/featherless/ssh:ro" -v "$work/banner.sh:/etc/profile.d/10-lab-banner.sh:ro" \
    -e FEATHERLESS_AUTHORIZED_KEYS_PATH=/run/featherless/ssh/authorized_keys -e FEATHERLESS_SSH_TMUX_PATH=/run/featherless/ssh/tmux \
    $tools -e LAB_IMAGE_VAR=from-container \
    --entrypoint /run/featherless/init/featherless-init "$image" \
    -- sh -c 'trap "echo got-term; exit 7" TERM; echo "instance-command pid=$$"; while :; do sleep 1; done' >/dev/null

  started=$(date +%s)
  until on "$host" true >/dev/null 2>&1; do
    [ $(($(date +%s) - started)) -lt 300 ] || break
    sleep 2
  done
  if ! on "$host" true >/dev/null 2>&1; then
    check "SSH ready" "not after 300 s; init.log: $(docker exec "$host" tail -3 /run/featherless/state/init.log | tr '\n' ' ')"
    docker rm -f "$host" >/dev/null
    continue
  fi
  check "SSH ready after $(($(date +%s) - started)) s" ok

  logs=$(docker logs "$host" 2>&1)
  [ "$logs" = "instance-command pid=1" ] && check "instance command is PID 1, container output is only its own" ok \
    || check "container output" "$logs"

  # Resolved, since some distributions link /usr/local/sbin to bin and put it first on PATH.
  cli=$(docker exec "$host" sh -c 'readlink -f "$(command -v featherless-cloud)"; featherless-cloud --version')
  [ "$cli" = "/usr/local/bin/featherless-cloud
$cli_version" ] && check "the instance command finds featherless-cloud in /usr/local/bin" ok || check "CLI for the command" "$(echo "$cli" | tr '\n' ' ')"
  got=$(on "$host" 'featherless-cloud --version')
  [ "$got" = "$cli_version" ] && check "an SSH session runs featherless-cloud" ok || check "CLI over SSH" "${got:-none}"

  jupyter_lab "$host"
  logs=$(docker logs "$host" 2>&1)
  [ "$logs" = "instance-command pid=1" ] && check "the tools write nothing to the container's output" ok || check "container output with tools" "$logs"

  container_path=$(docker exec "$host" sh -c 'echo $PATH')
  got=$(on "$host" 'echo "$(id -un) $LAB_IMAGE_VAR $PATH"')
  case $got in
    "root from-container "*"$container_path") check "login as root with the container environment" ok ;;
    *) check "environment" "$got (container PATH $container_path)" ;;
  esac

  tty_session "$host" $'\002d' >/dev/null
  sessions=$(on "$host" 'tmux ls -F "#{session_name}"' 2>&1)
  [ "$sessions" = default ] && check "interactive login starts tmux session \"default\"" ok || check "auto tmux" "$sessions"
  server=$(on "$host" 'tmux display-message -p -t default "#{pid}"; command -v tmux')
  server_bin=$(on "$host" "readlink /proc/$(echo "$server" | head -1)/exe")
  [ "$(echo "$server" | tail -1) $server_bin" = "/run/featherless/init/bin/tmux /run/featherless/init/bin/tmux" ] \
    && check "the bundled tmux runs the session and answers on PATH" ok || check "bundled tmux" "server ${server_bin:-none}, PATH $(echo "$server" | tail -1)"

  banner=$(on "$host" 'pane=$(tmux capture-pane -p -t default -S -100); echo "$(echo "$pane" | grep -c "GPU CLOUD") $(echo "$pane" | grep -c LAB-BANNER)"')
  uptime=$(on "$host" 'tmux capture-pane -p -t default -S -100 | grep -m1 "^Uptime"')
  case $uptime in
    "Uptime"*" min"*) check "the banner shows the container's uptime" ok ;;
    *) check "banner uptime" "${uptime:-none}" ;;
  esac
  [ "$banner" = "1 0" ] && check "the Featherless banner shows inside the new session, the image's own banner does not repeat it" ok \
    || check "banner in session" "GPU CLOUD and LAB-BANNER counts: ${banner:-none}"
  second=$(on "$host" 'tmux new-window -t default; sleep 1; pane=$(tmux capture-pane -p -t default -S -100); echo "$(echo "$pane" | grep -c "GPU CLOUD") $(echo "$pane" | grep -c LAB-BANNER)"; tmux kill-window -t default')
  [ "$second" = "1 0" ] && check "a new window shows the banner too" ok || check "banner in new window" "GPU CLOUD and LAB-BANNER counts: ${second:-none}"

  pane_path=$(on "$host" 'tmux send-keys -t default "echo \$PATH > /tmp/pane-path" Enter; sleep 1; cat /tmp/pane-path')
  case $pane_path in
    *"$container_path") check "login shells keep the container PATH" ok ;;
    *) check "pane PATH" "$pane_path (container $container_path)" ;;
  esac

  pane_cli=$(on "$host" 'tmux send-keys -t default "featherless-cloud --version > /tmp/pane-cli" Enter; sleep 1; cat /tmp/pane-cli')
  [ "$pane_cli" = "$cli_version" ] && check "a tmux pane runs featherless-cloud" ok || check "CLI in a pane" "${pane_cli:-none}"

  rm -f "$work/keys/tmux"
  plain=$(tty_session "$host" $'echo "tmux=[$TMUX]"; exit\n' | grep -o 'tmux=\[[^]]*\]' | tail -1)
  [ "$plain" = "tmux=[]" ] && check "with the tmux setting off, a login stays a plain shell" ok || check "setting off" "${plain:-no shell output}"
  touch "$work/keys/tmux" && chmod 0444 "$work/keys/tmux"

  on "$host" 'tmux kill-server'
  tty_session "$host" $'\002d' xterm-ghostty >/dev/null
  sessions=$(on "$host" 'tmux ls -F "#{session_name}"' 2>&1)
  [ "$sessions" = default ] && check "a terminal the image has no terminfo for still starts tmux" ok || check "unknown TERM" "$sessions"

  docker exec fl-init-client sh -c "scp -q -i /root/id -P 22 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR /tmp/blob root@$host:/tmp/blob && scp -q -i /root/id -P 22 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@$host:/tmp/blob /tmp/blob.back && cmp -s /tmp/blob /tmp/blob.back" \
    && check "scp round trip" ok || check "scp" "failed"

  docker exec "$host" sh -c 'kill $(cat /run/featherless/state/sshd.pid)'
  sleep 7
  on "$host" true >/dev/null 2>&1 && check "sshd restarts after it is killed" ok || check "sshd restart" "SSH down 7 s after kill"

  on "$host" 'sh -c "sleep 1 &"; nohup sleep 2 >/dev/null 2>&1 &' >/dev/null 2>&1
  sleep 4
  zombies=$(docker exec "$host" sh -c 'for f in /proc/[0-9]*/status; do grep -q "^State:.*Z" "$f" 2>/dev/null && echo "$f"; done' | wc -l | tr -d ' ')
  [ "$zombies" = 0 ] && check "no zombies left by SSH sessions" ok || check "zombies" "$zombies"

  stop_started=$(date +%s)
  docker stop -t 10 "$host" >/dev/null
  code=$(docker inspect -f '{{.State.ExitCode}}' "$host")
  [ "$code" = 7 ] && docker logs "$host" 2>&1 | grep -q got-term \
    && check "SIGTERM reaches the instance command; exit code $code in $(($(date +%s) - stop_started)) s" ok \
    || check "SIGTERM" "exit code $code"

  docker cp "$host:/run/featherless/state/init.log" "$work/init.log" >/dev/null 2>&1 && grep -E 'Installed|Could not|No ' "$work/init.log" | sed 's/^/        /'
  docker rm -f "$host" >/dev/null
done

# Only an instance that picks the CLI gets it. The installed CLI belongs to
# the person: an upgrade replaces it, and an image that brings its own keeps it.
echo "== featherless-cloud ownership"
cli_on="-v $work/cli-only:/run/featherless/tools:ro -e FEATHERLESS_TOOLS_DIR=/run/featherless/tools"
got=$(docker run --rm --quiet --platform "linux/$arch" \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init debian:trixie-slim -- sh -c 'sleep 3; command -v featherless-cloud || echo none')
[ "$got" = none ] && check "nothing is installed without tools" ok || check "CLI without tools" "$got"
got=$(docker run --rm --quiet --platform "linux/$arch" $cli_on \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init debian:trixie-slim \
  -- sh -c 'sleep 3; printf "#!/bin/sh\necho upgraded\n" > /tmp/new && chmod +x /tmp/new && mv /tmp/new /usr/local/bin/featherless-cloud && featherless-cloud --version')
[ "$got" = upgraded ] && check "the installed CLI can be replaced in place" ok || check "CLI upgrade" "${got:-none}"
got=$(docker run --rm --quiet --platform "linux/$arch" $cli_on \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /bin/sh debian:trixie-slim \
  -c 'printf "#!/bin/sh\necho own\n" > /usr/bin/featherless-cloud && chmod +x /usr/bin/featherless-cloud && exec /run/featherless/init/featherless-init -- sh -c "sleep 3; featherless-cloud --version; ls /usr/local/bin"')
[ "$got" = own ] && check "an image's own featherless-cloud is left alone" ok || check "own CLI" "$(echo "$got" | tr '\n' ' ')"

# Tools install side by side: one whose install keeps failing holds back no
# other, and a tool's run command comes back after it exits.
echo "== tool runner"
docker rm -f fl-init-runner >/dev/null 2>&1
docker run -d --quiet --name fl-init-runner --platform "linux/$arch" \
  -v "$work/runner:/run/featherless/tools:ro" -e FEATHERLESS_TOOLS_DIR=/run/featherless/tools \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init debian:trixie-slim -- sleep infinity >/dev/null
sleep 4
docker exec fl-init-runner test -f /tmp/b-installed && check "a tool installs while another's install keeps failing" ok || check "runner" "b-quick not installed"
got=$(docker exec fl-init-runner cat /run/featherless/state/tools/a-broken.log)
case $got in
  *"Install failed with status 3; retrying in 15 s"*) check "a failed install is logged and retried" ok ;;
  *) check "failed install log" "$(echo "$got" | tail -2 | tr '\n' ' ')" ;;
esac
docker exec fl-init-runner sh -c 'kill $(head -1 /tmp/b-runs)'
sleep 7
[ "$(docker exec fl-init-runner sh -c 'wc -l < /tmp/b-runs' | tr -d ' ')" = 2 ] \
  && check "a run command restarts after it exits" ok || check "run restart" "$(docker exec fl-init-runner cat /tmp/b-runs | tr '\n' ' ')"
[ -z "$(docker logs fl-init-runner 2>&1)" ] && check "the runner writes nothing to the container's output" ok || check "runner output" "$(docker logs fl-init-runner 2>&1 | tail -2)"
docker rm -f fl-init-runner >/dev/null

# An image without a package manager runs its command and gives up on SSH at once.
echo "== busybox:1.37, no package manager"
docker rm -f fl-init-busybox >/dev/null 2>&1
docker run -d --quiet --name fl-init-busybox --platform "linux/$arch" \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init busybox:1.37 -- sleep infinity >/dev/null
sleep 5
log=$(docker exec fl-init-busybox cat /run/featherless/state/init.log)
case $log in
  *"No sshd; SSH is unavailable"*) check "SSH is reported unavailable without retrying" ok ;;
  *) check "no package manager" "$(echo "$log" | tail -2 | tr '\n' ' ')" ;;
esac
# The browser terminal still gets tmux: the bundle needs neither a package manager nor terminfo.
got=$(docker exec fl-init-busybox /bin/sh -c 'PATH=/run/featherless/init/bin:$PATH; tmux new-session -d -s default && tmux ls -F "#{session_name}"')
[ "$got" = default ] && check "the bundled tmux runs without a package manager" ok || check "tmux without a package manager" "${got:-none}"
docker rm -f fl-init-busybox >/dev/null

# An image without a shell runs only its command, as it would without featherless-init.
echo "== distroless python3, no shell"
# The Docker CLI's image-mount warning is stderr; compare only the command's stdout.
got=$(docker run --rm --quiet --platform "linux/$arch" \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init gcr.io/distroless/python3-debian12:latest \
  -- python3 -c 'import os; print(os.getpid(), os.path.exists("/run/featherless/state"))')
[ "$got" = "1 False" ] && check "the command runs as PID 1 and nothing else starts" ok || check "no shell" "$got"

# The SSH side needs root; a non-root container's output stays its own.
echo "== debian:trixie-slim as uid 1000"
got=$(docker run --rm --quiet --platform "linux/$arch" --user 1000 \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init debian:trixie-slim -- sh -c 'echo "$$"')
[ "$got" = 1 ] && check "the command runs as PID 1 and the output is only its own" ok || check "non-root" "$(echo "$got" | tr '\n' ' ')"
got=$(docker run --rm --quiet --platform "linux/$arch" --user 1000 $cli_on \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init debian:trixie-slim -- sh -c 'sleep 3; command -v featherless-cloud || echo none')
[ "$got" = none ] && check "nothing is installed as a non-root user" ok || check "non-root CLI" "$got"
got=$(docker run --rm --quiet --platform "linux/$arch" --user 1000 \
  --mount "type=image,source=$bundle,target=/run/featherless/init" \
  --entrypoint /run/featherless/init/featherless-init debian:trixie-slim \
  -- sh -c 'PATH=/run/featherless/init/bin:$PATH; tmux new-session -d -s default && tmux ls -F "#{session_name}"')
[ "$got" = default ] && check "the bundled tmux runs as a non-root user" ok || check "non-root tmux" "${got:-none}"

exit "$failed"
