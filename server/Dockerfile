FROM ubuntu:22.04

RUN apt-get update && \
    apt-get install -y nginx sudo && \
    rm -rf /var/lib/apt/lists/*

RUN useradd -m -s /bin/bash admin && echo "admin:ubuntu" | chpasswd

RUN echo 'admin ALL=(ALL) NOPASSWD:ALL' >> /etc/sudoers

COPY ./server_code /home/admin/server_code
COPY nginx.conf /etc/nginx/nginx.conf

RUN chown -R admin:admin /home/admin/server_code

RUN mkdir -p /server_data && chown -R admin:admin /server_data

VOLUME /server_data

EXPOSE 80

RUN chmod +x /home/admin/server_code/start_server.sh

USER admin

CMD ["/home/admin/server_code/start_server.sh"]
