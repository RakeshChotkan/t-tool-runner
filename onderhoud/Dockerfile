# Klein image voor de stack t-tool-onderhoud: alleen onderhoud.sh met bash, curl en jq
# (coreutils voor 'date -d', findutils voor 'find -mmin'). Los van het runner-image.
FROM alpine:3
LABEL org.opencontainers.image.source=https://github.com/RakeshChotkan/t-tool-runner
RUN apk add --no-cache bash curl jq tzdata coreutils findutils
COPY onderhoud.sh /onderhoud.sh
RUN chmod +x /onderhoud.sh
ENTRYPOINT ["/onderhoud.sh"]
