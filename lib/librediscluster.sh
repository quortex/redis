#!/bin/bash
# Copyright Broadcom, Inc. All Rights Reserved.
# SPDX-License-Identifier: APACHE-2.0
#
# Bitnami Redis Cluster library

# shellcheck disable=SC1090,SC1091

# Load Generic Libraries
. "$(dirname "${BASH_SOURCE[0]}")/libfile.sh"
. "$(dirname "${BASH_SOURCE[0]}")/liblog.sh"
. "$(dirname "${BASH_SOURCE[0]}")/libnet.sh"
. "$(dirname "${BASH_SOURCE[0]}")/libos.sh"
. "$(dirname "${BASH_SOURCE[0]}")/libvalidations.sh"

# Functions

#########################
## Recovers the cluster when using dynamic IPs by changing them in the nodes.conf
# Globals:
#   REDIS_*
# Arguments:
#   None
# Returns:
#   None
#########################
redis_cluster_update_ips() {
    read -ra nodes <<< "$(tr ',;' ' ' <<< "${REDIS_NODES}")"
    declare -A host_2_ip_array # Array to map hosts and IPs
    # Update the IPs when a number of nodes > quorum change their IPs
    if [[ ! -f "${NODE_CONF_DIR}/nodes.sh" || ! -f "${NODE_CONF_DIR}/nodes.conf" ]]; then
        # It is the first initialization so store the nodes
        for node in "${nodes[@]}"; do
            read -r -a host_and_port <<< "$(to_host_and_port "$node")"
            ip=$(wait_for_dns_lookup "${host_and_port[0]}" "$REDIS_DNS_RETRIES" 5)
            host_2_ip_array["$node"]="$ip"
        done
        echo "Storing map with hostnames and IPs"
        declare -p host_2_ip_array >"${NODE_CONF_DIR}/nodes.sh"
    else
        # The cluster was already started
        . "${NODE_CONF_DIR}/nodes.sh"
        # Update the IPs in the nodes.conf
        for node in "${nodes[@]}"; do
            read -r -a host_and_port <<< "$(to_host_and_port "$node")"
            newIP=$(wait_for_dns_lookup "${host_and_port[0]}" "$REDIS_DNS_RETRIES" 5)
            # The node can be new if we are updating the cluster, so catch the unbound variable error
            if [[ ${host_2_ip_array[$node]+true} ]]; then
                info "Changing old IP ${host_2_ip_array[$node]} by the new one ${newIP}"
                nodesFile=$(sed "s/ ${host_2_ip_array[$node]}:/ $newIP<NEWIP>:/g" "${NODE_CONF_DIR}/nodes.conf")
                echo "$nodesFile" >"${NODE_CONF_DIR}/nodes.conf"
            fi
            host_2_ip_array["$node"]="$newIP"
        done
        replace_in_file "${NODE_CONF_DIR}/nodes.conf" "<NEWIP>:" ":" false
        declare -p host_2_ip_array >"${NODE_CONF_DIR}/nodes.sh"
    fi
}

#########################
## Assigns a port to the host if one is not set using redis defaults
# Globals:
#   REDIS_*
# Arguments:
#   $1 - redis host or redis host and port
# Returns:
#   - 2 element Array of host and port
#########################
to_host_and_port() {
    local host="${1:?host is required}"
    read -r -a host_and_port <<< "$(echo "$host" | tr ":" " ")"

    if [ "${#host_and_port[*]}" -eq "1" ]; then
        if is_boolean_yes "$REDIS_TLS_ENABLED"; then
            host_and_port=("${host_and_port[0]}" "${REDIS_TLS_PORT_NUMBER}")
        else
            host_and_port=("${host_and_port[0]}" "${REDIS_PORT_NUMBER}")
        fi
    fi

    echo "${host_and_port[*]}"
}
