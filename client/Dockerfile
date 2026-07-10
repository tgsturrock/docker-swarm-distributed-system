FROM ubuntu:22.04

RUN apt-get update && \
    apt-get install -y curl && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /home

COPY ./client_code/ping_server.sh /home/ping_server.sh

RUN chmod +x /home/ping_server.sh

ENTRYPOINT ["/home/ping_server.sh"]
