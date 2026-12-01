# Opcional: o caminho recomendado é o binário com a unit systemd
# (deploy/carteiro.service). Em container, publique 25:2525 e confira que o
# carteiro vê o IP real de quem conecta (no log, campo ip=): onde o
# userland-proxy do Docker atende (por exemplo IPv6 sem ip6tables), ele vê o
# IP do bridge, o que estraga SPF/DMARC e o limite por IP.
#
# Imagem FROM scratch: só o binário estático (musl). As raízes TLS vêm
# embutidas (webpki-roots) e o /etc/resolv.conf é o que o Docker monta.
#
#   docker build --build-arg REVISAO=$(git rev-parse --short HEAD) -t carteiro .
#
# O release (.github/workflows/release.yml) não compila de novo: passa
# ORIGEM=pronto e põe em dist/imagem/<arch>/ o binário dos pacotes e a pasta
# vazia do spool.
ARG ORIGEM=compilado

FROM docker.io/library/rust:1.99-slim-trixie@sha256:7eab7ce19273ce785e0ca7578bdf7bc1fcbae621775a8197379a04c9f6e03cd5 AS compilado
RUN apt-get update \
 && apt-get install -y --no-install-recommends musl-tools \
 && rm -rf /var/lib/apt/lists/* \
 && rustup target add "$(uname -m)-unknown-linux-musl"
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY src src
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/src/target \
    alvo="$(uname -m)-unknown-linux-musl" \
 && cargo build --release --locked --target "$alvo" \
 && install -Dm755 "target/$alvo/release/carteiro" /out/carteiro \
 && install -d /out/spool

FROM scratch AS pronto
ARG TARGETARCH
COPY dist/imagem/${TARGETARCH}/ /out/

FROM ${ORIGEM} AS binario

FROM scratch
ARG REVISAO=desconhecida
LABEL org.opencontainers.image.source="https://github.com/LLawli/carteiro" \
      org.opencontainers.image.revision="$REVISAO" \
      org.opencontainers.image.licenses="GPL-3.0-or-later"
COPY --from=binario /out/carteiro /usr/local/bin/carteiro
# /var/lib primeiro, de root: o --chown abaixo valeria para as pastas pai
# que ele mesmo criasse
COPY --from=binario /out/spool/ /var/lib/
COPY --from=binario --chown=10025:10025 --chmod=0700 /out/spool/ /var/lib/carteiro/
USER 10025:10025
EXPOSE 2525
# monte a config em /etc/carteiro (com escutar = ["0.0.0.0:2525", "[::]:2525"])
# e os segredos em /run/secrets, com cliente_oauth/token absolutos
ENTRYPOINT ["/usr/local/bin/carteiro"]
CMD ["servir", "/etc/carteiro/carteiro.toml"]
