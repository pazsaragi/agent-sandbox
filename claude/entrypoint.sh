#!/bin/bash
# Entrypoint — runs as root, installs iptables rules, then drops to `agent`.
#
# Security model:
#   1. UID-owner iptables rules mean the `agent` user can ONLY send packets
#      to SQUID_IP:SQUID_PORT.  Every other outbound connection is dropped at
#      the kernel level, even if a tool tries to bypass the proxy env vars.
#   2. Root and system UIDs are left unrestricted so container housekeeping
#      (DNS, healthchecks) still works.
#   3. After iptables setup we exec gosu to irreversibly drop to agent UID.

set -euo pipefail

SQUID_IP="${SQUID_IP:-172.28.0.2}"
SQUID_PORT="${SQUID_PORT:-3128}"
AGENT_UID=1000   # must match Dockerfile useradd -u

# ---- Verify we can reach the proxy before locking down ------------------
echo "[entrypoint] waiting for squid at ${SQUID_IP}:${SQUID_PORT}..."
for i in $(seq 1 30); do
    if bash -c "echo >/dev/tcp/${SQUID_IP}/${SQUID_PORT}" 2>/dev/null; then
        echo "[entrypoint] squid reachable"
        break
    fi
    echo "[entrypoint] attempt $i/30 — sleeping 2s"
    sleep 2
    if [ "$i" -eq 30 ]; then
        echo "[entrypoint] FATAL: squid not reachable after 60s" >&2
        exit 1
    fi
done

# ---- iptables rules for the agent user ----------------------------------
# Strategy: let everything through for root/system, restrict UID 1000 only.
#
# OUTPUT chain (packets leaving this container):
#   1. Loopback always allowed.
#   2. ESTABLISHED/RELATED allowed first (return packets for existing sockets).
#   3. agent UID: allow NEW TCP connections to squid only.
#   4. agent UID: drop everything else (blocks direct internet, internal nets,
#      and any attempt to reach the host subnet or Docker bridge IPs).
#   5. Non-agent traffic: allow (root, system processes, healthchecks).

iptables -F OUTPUT 2>/dev/null || true

# Rule 1 — loopback
iptables -A OUTPUT -o lo -j ACCEPT

# Rule 2 — established/related (covers ACKs, response data, ICMP errors)
iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# Rule 3 — agent user can open NEW connections to squid only
iptables -A OUTPUT \
    -m owner --uid-owner ${AGENT_UID} \
    -d "${SQUID_IP}" -p tcp --dport "${SQUID_PORT}" \
    -m state --state NEW \
    -j ACCEPT

# Rule 4 — drop all other NEW/UNTRACKED outbound from agent
iptables -A OUTPUT \
    -m owner --uid-owner ${AGENT_UID} \
    -j DROP

# Rule 5 — allow root/system (must come after agent drop rule)
iptables -A OUTPUT -j ACCEPT

echo "[entrypoint] iptables rules installed:"
iptables -L OUTPUT -n --line-numbers

# ---- Drop to non-root agent user ----------------------------------------
echo "[entrypoint] switching to agent (UID ${AGENT_UID})"
exec gosu agent "$@"
