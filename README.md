# Docker Swarm Distributed Client-Server System

Containerized client-server application demonstrating Docker Compose and Docker Swarm deployment. The project showcases multi-container orchestration, service discovery, overlay networking, and distributed deployment across multiple virtual machines.

---

## Features

- Docker Compose deployment (1 server, 3 clients)
- Docker Swarm deployment (1 server, 6 clients)
- Automated Swarm cluster initialization
- Overlay networking and built-in DNS service discovery
- Automatic deployment validation
- Request logging and statistics generation
- Docker Hub image distribution

---

## Technologies

- Docker
- Docker Compose
- Docker Swarm
- Bash
- Ubuntu 22.04
- libvirt / KVM

---

## Project Structure

```text
.
├── client/
├── server/
├── docker-compose.yml
├── client-server-stack.yaml
├── deploy.sh
├── setup_vms.sh
└── logs/
```

---

## Deployment

### Provision Virtual Machines (Optional)

```bash
./setup_vms.sh
```

Creates two Ubuntu worker virtual machines and installs Docker.

### Docker Compose

```bash
./deploy.sh -c
```

Deploys:

- 1 server
- 3 client containers

Runs the workload for 30 seconds, generates request statistics, then automatically cleans up.

### Docker Swarm

```bash
./deploy.sh -s
```

Deploys:

- 1 manager
- 2 worker nodes
- 1 server service
- 6 client replicas

Waits for the stack to converge, executes the workload for 30 seconds, generates request statistics, and removes the stack.

---

## Generated Logs

After each deployment:

```text
logs/
├── compose/
│   ├── nginx-access.log
│   └── request-stats.txt
└── swarm/
    ├── nginx-access.log
    └── request-stats.txt
```

Example:

```text
Request Statistics
==================
Total requests: 90

Requests by client IP:
45 10.0.1.10
45 10.0.1.11

HTTP status codes:
90 200
```

---

## Docker Images

```
tgsturrock/server:latest
tgsturrock/client:latest
```

---

## Concepts Demonstrated

- Containerization
- Docker Compose
- Docker Swarm
- Overlay networking
- Service discovery
- Distributed systems
- Infrastructure automation
