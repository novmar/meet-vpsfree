#!/usr/bin/env bash
# Test a nixpkgs PR on the test pair before it is merged.
#
#   ./test-nixpkgs-pr.sh <nixpkgs PR number | nixpkgs flake ref>
#
# test-meet/test-jvb01 run in the jvb11/jvb10 containers. The script builds the test pair from the
# PR's nixpkgs, drains jvb10+jvb11 and waits until they are empty, deploys the test pair (boot + reboot,
# the PR may change systemd) and checks it. Prosody errors are compared with production, so only new
# ones fail. On exit it always restores flake.nix/flake.lock and jvb10/jvb11.
# The test pair runs the PR head, i.e. nixpkgs master + the PR, not our nixos-26.11: expect source
# builds of uncached packages and a different systemd (restore reboots jvb10/jvb11 back to 26.11).
# Logs: /tmp/meet-pr-test-<timestamp>/. Exit code 0 = all checks passed.
set -euo pipefail
cd "$(dirname "$0")"

PROD_MASTER=37.205.14.113 TEST_MASTER=37.205.13.90 TEST_JVB=37.205.14.250
TEST_DOMAIN=test-meet.vpsfree.cz
WAIT_HOURS=${WAIT_HOURS:-12}
LOGDIR=/tmp/meet-pr-test-$(date +%Y%m%d-%H%M%S)
mkdir -p "$LOGDIR"

log() { echo "$(date '+%F %T') $*" | tee -a "$LOGDIR/summary.log"; }
nixf() { nix --extra-experimental-features 'nix-command flakes' "$@"; }
rsh() { ssh -n -o BatchMode=yes -o ConnectTimeout=10 "root@$1" "$2" 2>/dev/null; }
# confctl wants a TTY with a sane size; full output goes to the log dir
confctl() {
  local name=$1; shift
  script -qec "stty cols 200 rows 50; nix --extra-experimental-features 'nix-command flakes' develop -c confctl $*" \
    "$LOGDIR/confctl-$name.log" </dev/null >/dev/null
}
participants() { rsh "$1" 'curl -s localhost:8080/colibri/stats' | jq -r '.participants // "err"'; }
drain() { rsh "$1" "curl -s -o /dev/null -X POST localhost:8080/colibri/drain/$2"; }
# Journal of the last prosody start, from the start job (module errors are logged before "Started")
prosody_start_log() {
  rsh "$1" 'S=$(systemctl show prosody -p InactiveExitTimestamp --value)
    journalctl -u prosody --since "$S" --until "$(date -d "$S + 2 min" "+%F %T")" --no-pager -o cat'
}
# Start-up error lines with hosts and store paths stripped; fails if the window misses the start
prosody_errors() {
  local raw
  raw=$(prosody_start_log "$1")
  grep -q "Starting Prosody" <<<"$raw" || return 1
  grep -E "Unable to load module|Error initializing module|certmanager|error" <<<"$raw" \
    | sed -E "s/'[a-z0-9.-]+\.[a-z]+'/<host>/g; s|/nix/store/[^ ]*/||g" | sort -u || true
}

[ $# -eq 1 ] || { echo "usage: $0 <nixpkgs PR number | flake ref>" >&2; exit 2; }
git diff --quiet -- flake.nix flake.lock || { echo "flake.nix/flake.lock have local changes" >&2; exit 2; }
if [[ $1 =~ ^[0-9]+$ ]]; then
  REF=$(gh pr view "$1" --repo NixOS/nixpkgs --json headRepositoryOwner,headRepository,headRefOid \
    --jq '"github:\(.headRepositoryOwner.login)/\(.headRepository.name)/\(.headRefOid)"')
else
  REF=$1
fi
log "testing $REF (logs: $LOGDIR)"

DRAINED=0 SWAPPED=0
cleanup() {
  set +e
  git checkout -q -- flake.nix flake.lock
  if [ "$SWAPPED" = 1 ]; then
    log "restoring jvb10/jvb11 to production"
    confctl restore "deploy -y --reboot -t meet-jvb 'jvb1?' boot" && log "restored" || log "RESTORE FAILED, see $LOGDIR/confctl-restore.log"
  elif [ "$DRAINED" = 1 ]; then
    drain $TEST_JVB disable; drain $TEST_MASTER disable; log "drain disabled on jvb10/jvb11"
  fi
}
trap cleanup EXIT

# Test tooling first, so a broken environment fails before touching anything
PW_BROWSERS=$(nixf build --no-link --print-out-paths nixpkgs#playwright-driver.browsers)
PW_PY=$(nixf build --no-link --print-out-paths --impure \
  --expr 'let p = import (builtins.getFlake "nixpkgs") { }; in p.python3.withPackages (ps: [ ps.playwright ])')

# Machines use the nixos-stable channel; only the test pair is built and deployed from it here
sed -i -E "s|(\"nixpkgs__nixos-stable\"\.url = )\"[^\"]*\"|\1\"$REF\"|" flake.nix
grep -qF "\"$REF\"" flake.nix || { log "could not point nixpkgs__nixos-stable to $REF"; exit 1; }
nixf flake update nixpkgs__nixos-stable >"$LOGDIR/flake-update.log" 2>&1
log "building test pair"
confctl build "build -y -t test-meet '*'" || { log "BUILD FAILED, see $LOGDIR/confctl-build.log"; exit 1; }

log "draining jvb10/jvb11, waiting up to ${WAIT_HOURS}h for them to empty"
DRAINED=1
drain $TEST_JVB enable; drain $TEST_MASTER enable
deadline=$(( $(date +%s) + WAIT_HOURS * 3600 ))
until [ "$(participants $TEST_JVB)" = 0 ] && [ "$(participants $TEST_MASTER)" = 0 ]; do
  [ "$(date +%s)" -lt "$deadline" ] || { log "jvb10/jvb11 still busy after ${WAIT_HOURS}h, giving up"; exit 1; }
  sleep 120
done

prosody_errors $PROD_MASTER >"$LOGDIR/prosody-errors-prod.txt" \
  || { log "could not read the production prosody start log, not deploying"; exit 1; }
log "deploying test pair"
SWAPPED=1
confctl deploy "deploy -y --reboot -t test-meet '*' boot" || { log "DEPLOY FAILED, see $LOGDIR/confctl-deploy.log"; exit 1; }

FAILED=0
check() { if eval "$2"; then log "PASS  $1"; else log "FAIL  $1"; FAILED=1; fi; }

for _ in $(seq 18); do
  [ "$(rsh $TEST_MASTER 'curl -s localhost:8888/metrics' | sed -n 's/^jitsi_jicofo_bridge_selector_bridge_count_operational //p')" = 1.0 ] && break
  sleep 10
done
log "versions: $(rsh $TEST_MASTER 'nixos-version; grep -o "jitsi-meet-prosody-[0-9.]*" /etc/prosody/prosody.cfg.lua | head -1; readlink -f /etc/nginx/nginx.conf >/dev/null; ls /nix/store | grep -oE "^[a-z0-9]{32}-(jicofo|jitsi-meet)-1\.[0-9.-]+$" | cut -c34- | sort -u | tr "\n" " "') | $(rsh $TEST_JVB 'ls /nix/store | grep -oE "jitsi-videobridge2-[0-9.]+-[0-9]+-g[0-9a-f]+$" | sort -u | tail -1')"
check "test-meet has no failed units" '[ -z "$(rsh $TEST_MASTER "systemctl --failed --no-legend")" ]'
check "test-jvb01 has no failed units" '[ -z "$(rsh $TEST_JVB "systemctl --failed --no-legend")" ]'
check "prosody, jicofo, nginx active" '[ "$(rsh $TEST_MASTER "systemctl is-active prosody jicofo nginx" | sort -u)" = active ]'
check "videobridge and coturn active" '[ "$(rsh $TEST_JVB "systemctl is-active jitsi-videobridge2 coturn" | sort -u)" = active ]'
check "jicofo sees the test bridge" '[ "$(rsh $TEST_MASTER "curl -s localhost:8888/metrics" | sed -n "s/^jitsi_jicofo_bridge_selector_bridge_count_operational //p")" = 1.0 ]'
check "web https://$TEST_DOMAIN/ returns 200" '[ "$(curl -s -o /dev/null -w "%{http_code}" -m 15 https://$TEST_DOMAIN/)" = 200 ]'
check "prosody start log readable on test" 'prosody_errors $TEST_MASTER >"$LOGDIR/prosody-errors-test.txt"'
comm -13 "$LOGDIR/prosody-errors-prod.txt" "$LOGDIR/prosody-errors-test.txt" >"$LOGDIR/prosody-errors-new.txt"
check "no new prosody errors vs production" '[ ! -s "$LOGDIR/prosody-errors-new.txt" ]'
[ -s "$LOGDIR/prosody-errors-new.txt" ] && sed 's/^/        new: /' "$LOGDIR/prosody-errors-new.txt" | tee -a "$LOGDIR/summary.log"
[ "$(wc -l <"$LOGDIR/prosody-errors-test.txt")" -lt "$(wc -l <"$LOGDIR/prosody-errors-prod.txt")" ] \
  && log "INFO  $(comm -23 "$LOGDIR/prosody-errors-prod.txt" "$LOGDIR/prosody-errors-test.txt" | wc -l) production prosody error line(s) gone on test"
for mode in direct turn; do
  check "call ($mode)" 'PLAYWRIGHT_BROWSERS_PATH=$PW_BROWSERS PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS=true \
    $PW_PY/bin/python tests/call.py https://$TEST_DOMAIN $mode >>"$LOGDIR/calls.log" 2>&1'
done

[ "$FAILED" = 0 ] && log "RESULT: PASS ($REF)" || log "RESULT: FAIL ($REF)"
exit $FAILED
