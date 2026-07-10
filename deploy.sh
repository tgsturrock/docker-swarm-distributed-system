#!/bin/bash
set -e

CS_STACK="client-server-app"
NETWORK="client-server-network"

SERVER_IMAGE="tgsturrock/server:latest"
CLIENT_IMAGE="tgsturrock/client:latest"

SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

RUN_DURATION=30

usage() {
  echo "Usage: $0 [-c | -s]"
  echo "  -c  Run with Docker Compose"
  echo "  -s  Run with Docker Swarm"
  exit 1
}

get_vm_ip() {
  virsh domifaddr "$1" 2>/dev/null | awk '/ipv4/ {print $4}' | cut -d'/' -f1
}

cleanup_compose() {
  echo "--- Cleaning Docker Compose deployment ---"
  docker compose down 2>/dev/null || docker-compose down 2>/dev/null || true
}

cleanup_swarm() {
  echo "--- Cleaning Docker Swarm deployment ---"
  docker stack rm "$CS_STACK" 2>/dev/null || true
  sleep 5
  docker network rm "$NETWORK" 2>/dev/null || true
}


run_compose() {
  cleanup_compose

  echo "--- Pulling images ---"
  docker pull "$SERVER_IMAGE"
  docker pull "$CLIENT_IMAGE"

  echo "--- Starting Docker Compose deployment ---"
  docker compose up -d 2>/dev/null || docker-compose up -d

  SERVER_CONTAINER=$(docker ps --filter "name=serveur" -q | head -n 1)
  docker exec "$SERVER_CONTAINER" sh -c "truncate -s 0 /server_data/nginx-access.log"

  echo "--- Compose services ---"
  docker ps --filter "name=serveur" --filter "name=client"

  echo "--- Running workload for $RUN_DURATION seconds ---"
  sleep "$RUN_DURATION"

  collect_server_logs compose
  generate_log_stats compose

  echo "--- Stopping Compose deployment ---"
  cleanup_compose

  echo "--- Done ---"
}

setup_swarm() {
  echo "--- Initializing Swarm ---"

  if ! docker info | grep -q "Swarm: active"; then
    MANAGER_IP="192.168.122.1"
    docker swarm init --advertise-addr "$MANAGER_IP"
  else
    MANAGER_IP="192.168.122.1"
  fi

  TOKEN=$(docker swarm join-token -q worker)

  WORKER1_IP=$(get_vm_ip worker1)
  WORKER2_IP=$(get_vm_ip worker2)

  echo "--- Joining workers ---"

  for ip in "$WORKER1_IP" "$WORKER2_IP"; do
    echo "--- Connecting $ip ---"

  ssh $SSH_OPTS ubuntu@"$ip" "
      sudo docker swarm leave --force 2>/dev/null || true
      sudo docker swarm join --token $TOKEN $MANAGER_IP:2377
    "
  done
}

wait_for_swarm() {
  STACK=$1
  TIMEOUT=${2:-120}
  INTERVAL=2

  echo "--- Waiting for stack '$STACK' to converge ---"

  START_TIME=$(date +%s)

  while true; do
    SERVICES=$(docker stack services "$STACK" --format "{{.Name}}" 2>/dev/null)

    if [ -z "$SERVICES" ]; then
      echo "Services not created yet..."
      sleep "$INTERVAL"
      continue
    fi

    ALL_READY=true
    FAILED=false

    echo ""
    echo "Current status:"

    for SERVICE in $SERVICES; do
      DESIRED=$(docker service inspect "$SERVICE" \
        --format '{{.Spec.Mode.Replicated.Replicas}}' 2>/dev/null)

      RUNNING=$(docker service ls \
        --filter name="$SERVICE" \
        --format "{{.Replicas}}" | cut -d/ -f1)

      FAILED_TASKS=$(docker service ps "$SERVICE" \
        --filter "desired-state=running" \
        --format "{{.CurrentState}}" | grep -E "Rejected|Failed|Shutdown" | wc -l)

      echo " - $SERVICE → $RUNNING/$DESIRED"

      if [ "$FAILED_TASKS" -gt 0 ]; then
        echo "   Failed tasks detected in $SERVICE"
        FAILED=true
      fi

      if [ "$RUNNING" -ne "$DESIRED" ]; then
        ALL_READY=false
      fi
    done

    if $ALL_READY && ! $FAILED; then
      echo ""
      echo "Stack '$STACK' fully converged"
      break
    fi

    NOW=$(date +%s)
    if [ $((NOW - START_TIME)) -gt "$TIMEOUT" ]; then
      echo ""
      echo "Timeout waiting for stack '$STACK'"
      docker stack services "$STACK"
      exit 1
    fi

    sleep "$INTERVAL"
  done
}

run_swarm() {
  cleanup_swarm
  setup_swarm
  
  echo "--- Creating overlay network ---"
  docker network create --driver overlay "$NETWORK" 2>/dev/null || true

  echo "--- Pulling images on manager ---"
  docker pull "$SERVER_IMAGE"
  docker pull "$CLIENT_IMAGE"

  echo "--- Deploying stack ---"
  docker stack deploy -c client-server-stack.yaml "$CS_STACK"

  wait_for_swarm "$CS_STACK" 120
  
  SERVER_NODE=$(docker service ps "${CS_STACK}_server" \
  --filter "desired-state=running" \
  --format "{{.Node}}" | head -n 1)

  SERVER_IP=$(get_vm_ip "$SERVER_NODE")

  SERVER_CONTAINER=$(ssh $SSH_OPTS ubuntu@"$SERVER_IP" \
    "sudo docker ps --filter name=${CS_STACK}_server -q | head -n 1")

  ssh $SSH_OPTS ubuntu@"$SERVER_IP" \
    "sudo docker exec $SERVER_CONTAINER sh -c 'truncate -s 0 /server_data/nginx-access.log'"
  
  echo "--- Running workload for $RUN_DURATION seconds ---"
  sleep "$RUN_DURATION"

  collect_server_logs swarm
  generate_log_stats swarm

  echo "--- Stopping stack ---"
  docker stack rm "$CS_STACK"

  echo "--- Services ---"
  docker service ls
}

collect_server_logs() {
  echo "--- Collecting server access logs ---"
  MODE=$1
  
  mkdir -p "logs/$MODE"

  if [ "$MODE" = "compose" ]; then
    SERVER_CONTAINER=$(docker ps --filter "name=serveur" -q | head -n 1)

    if [ -z "$SERVER_CONTAINER" ]; then
      echo "Could not find Compose server container"
      exit 1
    fi

    docker cp "$SERVER_CONTAINER:/server_data/nginx-access.log" "logs/$MODE/nginx-access.log"

  elif [ "$MODE" = "swarm" ]; then
    SERVER_NODE=$(docker service ps "${CS_STACK}_server" \
      --filter "desired-state=running" \
      --format "{{.Node}}" | head -n 1)

    SERVER_IP=$(get_vm_ip "$SERVER_NODE")

    SERVER_CONTAINER=$(ssh $SSH_OPTS ubuntu@"$SERVER_IP" \
      "sudo docker ps --filter name=${CS_STACK}_server -q | head -n 1")

    if [ -z "$SERVER_CONTAINER" ]; then
      echo "Could not find Swarm server container"
      exit 1
    fi

    ssh $SSH_OPTS ubuntu@"$SERVER_IP" \
      "sudo docker cp $SERVER_CONTAINER:/server_data/nginx-access.log /tmp/nginx-access.log"

    scp $SSH_OPTS ubuntu@"$SERVER_IP":/tmp/nginx-access.log "logs/$MODE/nginx-access.log"

  else
    echo "Invalid log mode: $MODE"
    exit 1
  fi

  echo "Server access log saved to:"
  echo "logs/$MODE/nginx-access.log"
}

generate_log_stats() {
  echo "--- Generating request statistics ---"
  MODE=$1
  
  mkdir -p "logs/$MODE"
  
  LOG_FILE="logs/$MODE/nginx-access.log"
  STATS_FILE="logs/$MODE/request-stats.txt"



  if [ ! -f "$LOG_FILE" ]; then
    echo "No log file found"
    exit 1
  fi

  {
    echo "Request Statistics"
    echo "=================="
    echo ""
    echo "Total requests: $(wc -l < "$LOG_FILE")"
    echo ""
    echo "Requests by client IP:"
    awk '{print $1}' "$LOG_FILE" | sort | uniq -c | sort -nr
    echo ""
    echo "HTTP status codes:"
    awk '{print $9}' "$LOG_FILE" | sort | uniq -c | sort -nr
  } > "$STATS_FILE"

  cat "$STATS_FILE"

  echo ""
  echo "Stats saved to:"
  echo "$STATS_FILE"
}

[ $# -ne 1 ] && usage

case "$1" in
  -c)
    run_compose
    ;;
  -s)
    run_swarm
    ;;
  *)
    usage
    ;;
esac
