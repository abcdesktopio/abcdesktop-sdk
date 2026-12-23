#!/usr/bin/env bash
set -euo pipefail

namespace="$1"
replicas=$(kubectl -n "$namespace" get statefulset mongodb-od -o jsonpath='{.spec.replicas}')
[[ "$replicas" =~ ^[1-7]$ ]] || {
    echo "Unexpected StatefulSet replica count: $replicas" >&2
    exit 1
}

hosts=()
for ((index = 0; index < replicas; index++)); do
    hosts+=("mongodb-od-${index}.mongodb:27017")
done
seed_list=$(IFS=,; printf '%s' "${hosts[*]}")

javascript=$(cat <<'EOF'
const config = rs.conf();
const status = rs.status();
const commitment = db.adminCommand({replSetGetConfig: 1, commitmentStatus: true});
const members = status.members.map(member => {
    const configMember = config.members.find(candidate => candidate.host === member.name);
    return {
        id: configMember ? configMember._id : null,
        host: member.name,
        state: member.stateStr,
        health: member.health,
        uptimeSeconds: member.uptime,
        optimeDate: member.optimeDate,
        lastAppliedWallTime: member.lastAppliedWallTime,
        lastHeartbeatMessage: member.lastHeartbeatMessage
    };
});
printjson({
    replicaSet: status.set,
    primary: status.members.find(member => member.stateStr === "PRIMARY")?.name || null,
    configVersion: config.version,
    configCommitted: commitment.ok === 1 && commitment.commitmentStatus === true,
    members
});
EOF
)

kubectl -n "$namespace" exec mongodb-od-0 -c mongodb -- \
    bash -c '
        set -e
        username=$(cat /etc/abcdesktop/admin/MONGO_ROOT_USERNAME)
        password=$(cat /etc/abcdesktop/admin/MONGO_ROOT_PASSWORD)
        exec mongosh --quiet --host "rs0/$1" \
            --username "$username" --password "$password" \
            --authenticationDatabase admin --eval "$2"
    ' mongodb-status "$seed_list" "$javascript"
