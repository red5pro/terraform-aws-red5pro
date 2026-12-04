#!/bin/bash
############################################################################################################
# Open the Red5 Pro ports in the host nftables firewall (CIS hardened Ubuntu images)
#
# CIS hardened images run nftables with a default drop policy on the input and forward chains.
# The AWS security group still filters traffic by source, this script only accepts the same ports
# in the host firewall. Rules are written to /etc/nftables.d/red5pro.nft and included from
# /etc/nftables.conf, so they survive reboots (aws_ami_from_instance reboots the instance and the
# node image is used for every autoscaling node). The image's own ruleset is not modified.
############################################################################################################

# NFT_ENABLE="true"                                         # "true" - configure nftables, "false" - skip
# NFT_ALLOWED_PORTS="tcp:22,tcp:5080,udp:40000-65535"         # Comma separated protocol:port or protocol:from-to, protocol: tcp, udp or all
# NFT_DOCKER="false"                                        # "true" - accept traffic of the Docker bridge networks (Stream Manager, RabbitMQ)
# NFT_TABLE="inet filter"                                   # Table with the input/forward base chains of the image ruleset
# NFT_INPUT_CHAIN="input"
# NFT_FORWARD_CHAIN="forward"
# NFT_MAIN_CONF, NFT_RED5PRO_DIR, SYSCTL_DOCKER_CONF  # File locations, overridden only by tests/nftables

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_SUSPEND=1

NFT_TABLE="${NFT_TABLE:-inet filter}"
NFT_INPUT_CHAIN="${NFT_INPUT_CHAIN:-input}"
NFT_FORWARD_CHAIN="${NFT_FORWARD_CHAIN:-forward}"
NFT_MAIN_CONF="${NFT_MAIN_CONF:-/etc/nftables.conf}"
NFT_RED5PRO_DIR="${NFT_RED5PRO_DIR:-/etc/nftables.d}"
NFT_RED5PRO_CONF="$NFT_RED5PRO_DIR/red5pro.nft"
NFT_COMMENT="red5pro"
SYSCTL_DOCKER_CONF="${SYSCTL_DOCKER_CONF:-/etc/sysctl.d/99-red5pro-docker.conf}"

log_i() {
    log
    printf "\033[0;32m [INFO]  --- %s \033[0m\n" "${@}"
}
log_w() {
    log
    printf "\033[0;35m [WARN] --- %s \033[0m\n" "${@}"
}
log_e() {
    log
    printf "\033[0;31m [ERROR]  --- %s \033[0m\n" "${@}"
}
log() {
    echo -n "[$(date '+%Y-%m-%d %H:%M:%S')]"
}

check_nftables() {
    if ! command -v nft &>/dev/null; then
        log_e "nft command not found, the image does not use nftables. EXIT."
        exit 1
    fi
    # shellcheck disable=SC2086
    if ! nft list chain $NFT_TABLE "$NFT_INPUT_CHAIN" &>/dev/null; then
        log_e "Chain '$NFT_TABLE $NFT_INPUT_CHAIN' not found in the active ruleset. Set NFT_TABLE/NFT_INPUT_CHAIN. Current ruleset:"
        nft list ruleset
        exit 1
    fi
    if [[ "$NFT_DOCKER" == "true" ]]; then
        # shellcheck disable=SC2086
        if ! nft list chain $NFT_TABLE "$NFT_FORWARD_CHAIN" &>/dev/null; then
            log_e "Chain '$NFT_TABLE $NFT_FORWARD_CHAIN' not found in the active ruleset. Set NFT_FORWARD_CHAIN. EXIT."
            exit 1
        fi
    fi
}

# Remove the rules added by a previous run from the live ruleset (matched by comment)
delete_existing_rules() {
    local chain handle
    for chain in "$NFT_INPUT_CHAIN" "$NFT_FORWARD_CHAIN"; do
        # shellcheck disable=SC2086
        nft list chain $NFT_TABLE "$chain" &>/dev/null || continue
        # shellcheck disable=SC2086
        for handle in $(nft -a list chain $NFT_TABLE "$chain" | grep "comment \"$NFT_COMMENT\"" | sed -n 's/.*# handle \([0-9]\+\).*/\1/p'); do
            # shellcheck disable=SC2086
            nft delete rule $NFT_TABLE "$chain" handle "$handle"
        done
    done
}

# Rules are inserted at the top of the chains, so they apply even when the image ruleset
# ends a chain with an explicit drop rule instead of a drop policy.
generate_rules() {
    local entry protocol ports from_port to_port

    echo "# Managed by the Red5 Pro Terraform module (r5p_config_nftables.sh). Do not edit."
    echo "# Ports of the instance security group, source filtering is done by the security group."

    IFS=',' read -r -a entries <<<"$NFT_ALLOWED_PORTS"
    for entry in "${entries[@]}"; do
        entry="${entry// /}"
        [ -z "$entry" ] && continue
        protocol="${entry%%:*}"
        ports="${entry#*:}"
        from_port="${ports%%-*}"
        to_port="${ports#*-}"

        if [[ "$protocol" == "all" ]]; then
            echo "insert rule $NFT_TABLE $NFT_INPUT_CHAIN accept comment \"$NFT_COMMENT\""
            continue
        fi
        if [[ "$protocol" != "tcp" && "$protocol" != "udp" ]]; then
            log_w "Skip unsupported protocol in '$entry'" >&2
            continue
        fi
        if ! [[ "$from_port" =~ ^[0-9]+$ && "$to_port" =~ ^[0-9]+$ ]]; then
            log_w "Skip invalid port range in '$entry'" >&2
            continue
        fi
        if [[ "$from_port" == "$to_port" ]]; then
            echo "insert rule $NFT_TABLE $NFT_INPUT_CHAIN $protocol dport $from_port accept comment \"$NFT_COMMENT\""
        else
            echo "insert rule $NFT_TABLE $NFT_INPUT_CHAIN $protocol dport $from_port-$to_port accept comment \"$NFT_COMMENT\""
        fi
    done

    if [[ "$NFT_DOCKER" == "true" ]]; then
        echo "# Docker: containers to the host, and the forwarded traffic of the bridge networks (published ports, container egress)"
        echo "insert rule $NFT_TABLE $NFT_INPUT_CHAIN iifname \"docker0\" accept comment \"$NFT_COMMENT\""
        echo "insert rule $NFT_TABLE $NFT_INPUT_CHAIN iifname \"br-*\" accept comment \"$NFT_COMMENT\""
        echo "insert rule $NFT_TABLE $NFT_FORWARD_CHAIN iifname \"docker0\" accept comment \"$NFT_COMMENT\""
        echo "insert rule $NFT_TABLE $NFT_FORWARD_CHAIN oifname \"docker0\" accept comment \"$NFT_COMMENT\""
        echo "insert rule $NFT_TABLE $NFT_FORWARD_CHAIN iifname \"br-*\" accept comment \"$NFT_COMMENT\""
        echo "insert rule $NFT_TABLE $NFT_FORWARD_CHAIN oifname \"br-*\" accept comment \"$NFT_COMMENT\""
    fi
}

persist_rules() {
    log_i "Include $NFT_RED5PRO_CONF from $NFT_MAIN_CONF"
    if [ ! -f "$NFT_MAIN_CONF" ]; then
        log_e "$NFT_MAIN_CONF not found, the rules would not survive a reboot. EXIT."
        exit 1
    fi
    if [ ! -f "$NFT_MAIN_CONF.red5pro.bak" ]; then
        cp -p "$NFT_MAIN_CONF" "$NFT_MAIN_CONF.red5pro.bak"
    fi
    if ! grep -qF "include \"$NFT_RED5PRO_CONF\"" "$NFT_MAIN_CONF"; then
        printf '\n# Red5 Pro ports (Red5 Pro Terraform module)\ninclude "%s"\n' "$NFT_RED5PRO_CONF" >>"$NFT_MAIN_CONF"
    fi

    log_i "Check the full nftables configuration"
    if ! nft -c -f "$NFT_MAIN_CONF"; then
        log_e "nftables configuration check failed, restoring $NFT_MAIN_CONF. EXIT."
        cp -p "$NFT_MAIN_CONF.red5pro.bak" "$NFT_MAIN_CONF"
        exit 1
    fi

    systemctl enable nftables.service
}

# Docker needs IPv4 forwarding, the CIS benchmark disables it (net.ipv4.ip_forward = 0).
# The 99- prefix keeps it after the CIS sysctl files.
config_docker_forwarding() {
    log_i "Enable IPv4 forwarding for Docker in $SYSCTL_DOCKER_CONF"
    echo 'net.ipv4.ip_forward = 1' >"$SYSCTL_DOCKER_CONF"
    sysctl -p "$SYSCTL_DOCKER_CONF"
}

if [[ "$NFT_ENABLE" != "true" ]]; then
    log_i "SKIP: nftables configuration (NFT_ENABLE=$NFT_ENABLE)"
    exit 0
fi

log_i "Configure nftables for Red5 Pro, ports: $NFT_ALLOWED_PORTS, Docker: $NFT_DOCKER"

check_nftables

mkdir -p "$NFT_RED5PRO_DIR"
generate_rules >"$NFT_RED5PRO_CONF"
log_i "Rules in $NFT_RED5PRO_CONF:"
cat "$NFT_RED5PRO_CONF"

persist_rules

log_i "Apply the rules to the live ruleset"
delete_existing_rules
if ! nft -f "$NFT_RED5PRO_CONF"; then
    log_e "Failed to apply $NFT_RED5PRO_CONF. EXIT."
    exit 1
fi

if [[ "$NFT_DOCKER" == "true" ]]; then
    config_docker_forwarding
fi

log_i "nftables configuration completed"
# shellcheck disable=SC2086
nft list chain $NFT_TABLE "$NFT_INPUT_CHAIN"
