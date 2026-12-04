# Static Docker CLI: the scripts drive the VPN container through the host's Docker socket
FROM docker:27.5-cli AS dockercli

FROM python:3.12-slim
COPY --from=dockercli /usr/local/bin/docker /usr/local/bin/docker

# bash, awk (mawk), coreutils and openssl already ship with the base image
RUN pip install --no-cache-dir flask==3.0.3 gunicorn==22.0.0 segno==1.6.1

WORKDIR /app
COPY app.py entrypoint.sh ./
COPY static ./static
RUN chmod +x /app/entrypoint.sh

EXPOSE 8443
ENTRYPOINT ["/app/entrypoint.sh"]
