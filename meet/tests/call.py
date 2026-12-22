"""Two headless participants join a fresh room and must reach ICE connected through the bridge.

Usage: call.py <base-url> <direct|turn>
Prints one JSON line per participant; exit code 0 only if both are connected (via a TURN relay for "turn").
Run through test-nixpkgs-pr.sh, which provides Playwright and its browsers from nixpkgs.
"""

import json
import sys
import time
import uuid

from playwright.sync_api import sync_playwright

PROBE = """async () => {
  const room = window.APP?.conference?._room;
  const pc = room?.jvbJingleSession?.peerconnection?.peerconnection;
  if (!pc) return { ice: null };
  const stats = await pc.getStats();
  const byId = {};
  stats.forEach((s) => (byId[s.id] = s));
  let pair = null;
  stats.forEach((s) => {
    if (s.type === "transport" && s.selectedCandidatePairId) pair = byId[s.selectedCandidatePairId];
  });
  const local = pair && byId[pair.localCandidateId];
  const remote = pair && byId[pair.remoteCandidateId];
  return {
    ice: pc.iceConnectionState,
    others: room.getParticipants().length,
    local: local ? local.candidateType : null,
    remote: remote ? `${remote.address}:${remote.port}/${remote.protocol}` : null,
  };
}"""


def main():
    base, mode = sys.argv[1].rstrip("/"), sys.argv[2]
    hash_cfg = "config.prejoinConfig.enabled=false&userInfo.displayName=%22autotest%22"
    if mode == "turn":
        hash_cfg += "&config.forceTurnRelay=true"
    url = f"{base}/autotest{uuid.uuid4().hex[:12]}#{hash_cfg}"

    with sync_playwright() as p:
        browser = p.chromium.launch(
            args=["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream"]
        )
        pages = [browser.new_page() for _ in range(2)]
        for page in pages:
            page.goto(url, timeout=60_000)
        states = []
        for _ in range(45):
            states = [page.evaluate(PROBE) for page in pages]
            if all(s["ice"] in ("connected", "completed") and s["others"] == 1 for s in states):
                break
            time.sleep(2)
        browser.close()

    for s in states:
        print(json.dumps({"mode": mode, **s}))
    ok = all(s["ice"] in ("connected", "completed") and s["others"] == 1 for s in states)
    if mode == "turn":
        ok = ok and all(s["local"] == "relay" for s in states)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
