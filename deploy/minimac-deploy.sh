#!/usr/bin/env bash
# Operator-controlled activation; no remote SSH, DNS changes or Swarm operations.
set -Eeuo pipefail
fail() { echo "ERROR: $*" >&2; exit 1; }
[[ $# -eq 3 || ( $# -eq 4 && "$4" == "--apply" ) ]] || fail "Usage: $0 development|production IMAGE@sha256:DIGEST GIT_SHA [--apply]"
target=$1; image=$2; revision=$3
case "$target" in
  development) branch=dev; suffix=dev; project=hsp-simulator-dev; host=hsp-dev.greencity.net.br ;;
  production) branch=main; suffix=prod; project=hsp-simulator; host=hsp.greencity.net.br ;;
  *) fail "Unknown environment." ;;
esac
[[ "$image" =~ ^ghcr\.io\/sladesouzasantos\/hsp_simulator@sha256:[a-f0-9]{64}$ ]] || fail "Use exact published digest."
[[ "$revision" =~ ^[a-f0-9]{40}$ ]] || fail "Use full Git SHA."
dir="/opt/projects/$project"
echo "Plan: $target $dir $host $image $revision"
[[ ${4:-} == "--apply" ]] || exit 0
cd "$dir"
[[ $(pwd -P) == "$dir" && $(git branch --show-current) == "$branch" && $(git rev-parse HEAD) == "$revision" ]] || fail "Wrong checkout."
[[ -z $(git status --porcelain) ]] || fail "Checkout has changes."

template="$dir/deploy/nginx.$target.conf"
[[ -f "$template" && ! -L nginx.conf ]] || fail "Unexpected configuration."
[[ ! -e nginx.conf ]] || cmp -s "$template" nginx.conf || fail "Existing nginx.conf differs; review explicitly."
export DEPLOY_ENV="$suffix" DEPLOY_HOST="$host" DEPLOY_IMAGE="$image"
export NGINX_EDGE_NETWORK="${NGINX_EDGE_NETWORK:-nginx_default}"

proxy=(docker exec nginx-proxy)
compose=(docker compose -p "$project" -f "$dir/compose.minimac.yml")
state="$dir/.minimac-release"
[[ ! -L "$state" ]] || fail "Unexpected release-state symlink."
exec 9>/opt/projects/.static-nginx-deploy.lock
flock -n 9 || fail "Another proxy activation is running."
docker inspect -f '{{range $name, $_ := .NetworkSettings.Networks}}{{println $name}}{{end}}' nginx-proxy | grep -Fxq "$NGINX_EDGE_NETWORK" || fail "Proxy is not attached to edge network."
"${proxy[@]}" test -d "$dir"
"${proxy[@]}" nginx -t
"${compose[@]}" config -q
previous=''
if [[ -f "$state" ]]; then
  previous=$(cat "$state")
  [[ "$previous" =~ ^ghcr\.io\/sladesouzasantos\/hsp_simulator@sha256:[a-f0-9]{64}$ ]] || fail "Invalid previous release state."
else
  [[ -z $(docker ps -aq --filter "label=com.docker.compose.project=$project") ]] || fail "Existing unmanaged Compose project; review explicitly."
  [[ ! -e nginx.conf ]] || fail "Existing unmanaged proxy config; review explicitly."
fi
docker pull "$image"
[[ $(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$image") == "$revision" ]] || fail "Image revision differs."
activated=0; created_config=0
tmp_conf="$dir/.minimac-nginx-$$"; tmp_state="$dir/.minimac-state-$$"
cleanup() {
  rc=$?
  trap - EXIT
  set +e
  rm -f -- "$tmp_conf" "$tmp_state"
  if [[ $rc -ne 0 && $activated -eq 1 ]]; then
    [[ "$created_config" == 0 ]] || rm -f -- nginx.conf
    "${proxy[@]}" nginx -t && "${proxy[@]}" nginx -s reload || echo "CRITICAL: inspect proxy manually." >&2
    if [[ -n "$previous" ]]; then
      DEPLOY_IMAGE="$previous" "${compose[@]}" up -d --wait --wait-timeout 180 || echo "CRITICAL: restore previous application manually." >&2
    else
      "${compose[@]}" down || echo "CRITICAL: inspect failed application manually." >&2
    fi
  fi
  exit "$rc"
}
trap cleanup EXIT
activated=1
"${compose[@]}" up -d --wait --wait-timeout 180
if [[ ! -e nginx.conf ]]; then
  created_config=1
  install -m 0644 "$template" "$tmp_conf"
  mv -T "$tmp_conf" nginx.conf
fi
"${proxy[@]}" nginx -t
"${proxy[@]}" nginx -s reload
ready=0
for attempt in {1..12}; do
  if bash deploy/smoke.sh http://127.0.0.1 "$host"; then
    ready=1; break
  fi
  sleep 2
done
[[ $ready -eq 1 ]] || fail "Shared proxy smoke failed."
printf '%s\n' "$image" > "$tmp_state"
mv -T "$tmp_state" "$state"
echo "Verified local release: $host $revision"
echo "Cloudflare publication and public smoke are separate operator steps."
