#!/usr/bin/env bash
set -euo pipefail

IFACE="${IFACE:-eth0}"
CONF=/etc/corerad/corerad.toml

[[ -e "$CONF" ]] || { echo "$CONF missing, run install-corerad.sh first" >&2; exit 1; }

WAN_IFACE="${WAN_IFACE:-$IFACE}"
SYNC_BIN=/usr/local/bin/corerad-mtu-sync.sh

# warn only: kernel must accept RA and its MTU option on WAN
PROC="/proc/sys/net/ipv6/conf/$WAN_IFACE"
[[ -d $PROC ]] || { echo "interface $WAN_IFACE not found" >&2; exit 1; }
ra="$(<"$PROC/accept_ra")"
fwd="$(<"$PROC/forwarding")"
ra_mtu="$(<"$PROC/accept_ra_mtu")"
if ! [[ $ra == 2 || ( $ra == 1 && $fwd == 0 ) ]] || [[ $ra_mtu != 1 ]]; then
    echo "WARNING: $WAN_IFACE ignores RA MTU (accept_ra=$ra forwarding=$fwd accept_ra_mtu=$ra_mtu)" >&2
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
ExecStart=$SYNC_BIN $WAN_IFACE $CONF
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
