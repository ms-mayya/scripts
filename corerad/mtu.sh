#!/usr/bin/env bash
# Usage: curl -fsSL https://raw.githubusercontent.com/ms-mayya/scripts/refs/heads/main/corerad/mtu.sh | bash -s -- [IFACE]
set -euo pipefail

IFACE="${1:-${IFACE:-eth0}}"
CONF=/etc/corerad/corerad.toml

[[ -e "$CONF" ]] || { echo "$CONF missing, run corerad/install.sh first" >&2; exit 1; }

SYNC_BIN=/usr/local/bin/corerad-mtu-sync.sh

PROC="/proc/sys/net/ipv6/conf/$IFACE"
[[ -d $PROC ]] || { echo "interface $IFACE not found" >&2; exit 1; }
ra="$(<"$PROC/accept_ra")"
fwd="$(<"$PROC/forwarding")"
ra_mtu="$(<"$PROC/accept_ra_mtu")"
if ! [[ $ra == 2 || ( $ra == 1 && $fwd == 0 ) ]] || [[ $ra_mtu != 1 ]]; then
    echo "WARNING: $IFACE ignores RA MTU (accept_ra=$ra forwarding=$fwd accept_ra_mtu=$ra_mtu)" >&2
fi

grep -qE '^\s*mtu\s*=' "$CONF" || sed -i -E '/^\s*advertise\s*=\s*true/a mtu = 0' "$CONF"

cat > "$SYNC_BIN" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

SYSCTL="/proc/sys/net/ipv6/conf/$1/mtu"
CONF="$2"

grep -qE '^\s*mtu\s*=' "$CONF" || { echo "no mtu line in $CONF" >&2; exit 78; }

while true; do
    if [[ -r $SYSCTL ]] && mtu="$(<"$SYSCTL")" && (( mtu >= 1280 )); then
        cur="$(sed -nE 's/^\s*mtu\s*=\s*([0-9]+).*/\1/p' "$CONF" | head -n1)"
        if [[ $mtu != "$cur" ]]; then
            sed -i -E "s/^(\s*mtu\s*=\s*)[0-9]+/\1$mtu/" "$CONF"
            systemctl restart corerad
            echo "MTU $cur -> $mtu"
        fi
    fi
    sleep 2
done
EOF
chmod +x "$SYNC_BIN"

cat > /etc/systemd/system/corerad-mtu-sync.service <<EOF
[Unit]
Description=Sync upstream RA MTU to CoreRAD
After=corerad.service

[Service]
ExecStart=$SYNC_BIN $IFACE $CONF
Restart=always
RestartSec=10
RestartPreventExitStatus=78

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable corerad-mtu-sync
systemctl restart corerad corerad-mtu-sync
systemctl status corerad-mtu-sync
