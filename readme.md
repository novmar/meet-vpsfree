meet.vpsfree.cz
===============
Jitsi Meet on vpsFree NixOS containers, managed by [confctl](https://github.com/vpsfreecz/confctl) v3 as a flake:
`cd meet && nix develop`, then `confctl ...`.

Pins live in `meet/flake.lock`. Machines use the channels `nixos-stable` (input `nixpkgs__nixos-stable`,
currently `nixos-26.11`) and `vpsadminos-staging`; the root `nixpkgs` input only evaluates confctl itself.

- update: `confctl inputs update --all` (or `confctl inputs channel update nixos-stable`), then build/test/deploy below
- NixOS release bump: change the `nixpkgs__nixos-stable` URL in `flake.nix`; it must stay a flake input
  (confctl uses its `lib.nixosSystem`). Check `environments/base.nix` still imports the `stable/`
  vpsAdminOS container module.
- confctl itself is the `confctl` input, pinned to a tag; v4 drops swpins and is a deliberate bump.

- `environments/meet.nix` - master (prosody, jicofo, nginx), parametrized by domain
- `environments/jvb.nix` - videobridge, parametrized by master domain
- `environments/base.nix` - shared container base
- `environments/turn.nix` - coturn, on jvb1 / test-jvb01

Testing a new setup
-------------------
`jvb10` and `jvb11` share their containers with the test cluster:

| container     | production | test         |
|---------------|------------|--------------|
| 37.205.13.90  | jvb11      | test-meet    |
| 37.205.14.250 | jvb10      | test-jvb01   |

1. `confctl deploy --reboot -t test-meet '*' boot`, verify https://test-meet.vpsfree.cz
2. `confctl deploy --reboot -t meet-nixos '*' boot` (master + jvb1..11, jvb10/11 go back to production)

Never deploy all machines at once, the pairs above would overwrite each other.

Use `boot` + `--reboot` when the systemd version changes: a live `switch` re-executes
PID1 and on cgroup v1 nodes the container hung (systemd 257 -> 262, Nov 2026).

Testing a nixpkgs PR
--------------------
`meet/test-nixpkgs-pr.sh <PR number | nixpkgs flake ref>` builds the test pair from the PR's nixpkgs,
drains jvb10/jvb11 and waits until they are empty, deploys the test pair (boot + reboot) and checks it:
failed units, services, jicofo bridge, web, prosody errors new compared to production, and two-browser
calls direct and through TURN (`meet/tests/call.py`, Playwright from nixpkgs). It always restores
`flake.nix`/`flake.lock` and jvb10/jvb11 at the end. Logs in `/tmp/meet-pr-test-*`; exit code 0 = PASS.
Runs for as long as jvb10/jvb11 stay busy (`WAIT_HOURS`, default 12). The test pair runs the PR head
(nixpkgs master + PR, not 26.11), so uncached packages build from source and systemd may differ.

DNS
---
    auth.meet.vpsfree.cz       CNAME  meet.vpsfree.cz        # ACME SAN, prosody XMPP cert for jvb
    auth.test-meet.vpsfree.cz  CNAME  test-meet.vpsfree.cz
    turn.meet.vpsfree.cz       CNAME  jvb1.vpsfree.cz        # TURN (coturn on jvb1)
    turn.test-meet.vpsfree.cz  CNAME  test-jvb01.vpsfree.cz

TURN
----
coturn on jvb1 (`turn.meet.vpsfree.cz`) and test-jvb01 (`turn.test-meet.vpsfree.cz`), TURNS on 443/tcp,
TURN on 3478. Prosody hands out credentials (`external_services`). The shared secret is not in the repo:
`/secrets/turn/secret` on the master and the TURN host, root 0600, **no trailing newline**
(`openssl rand -hex 32 | tr -d '\n' > /secrets/turn/secret`). The relay only reaches the bridges.
