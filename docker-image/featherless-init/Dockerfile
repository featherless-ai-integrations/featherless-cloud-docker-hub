# syntax=docker/dockerfile:1.7
# Generated from templates/featherless-init.Dockerfile; run scripts/render-dockerfiles.
ARG BASE_IMAGE=alpine:3.22@sha256:5291449c3df73caf6ed85e649dec1b9e818b39a5d8c871e97afc13e9cd5e8fa8
FROM ${BASE_IMAGE} AS tini
RUN apk add --no-cache tini-static busybox-static file \
    && file /sbin/tini-static /bin/busybox.static | grep -c 'statically linked' | grep -qx 2

# tmux ships in the bundle, so every instance has the same tmux from its first
# second instead of after a package install, whatever the image's distribution.
FROM ${BASE_IMAGE} AS tmux
ARG TMUX_VERSION=3.8
RUN apk add --no-cache build-base bison pkgconf libevent-dev libevent-static ncurses-dev ncurses-static \
      ncurses-terminfo-base file
ADD --checksum=sha256:e79c699c7e949dccd0a4a125e17b8d1261e311b16979dbc8eb34542f3966d82e \
    https://github.com/tmux/tmux/releases/download/${TMUX_VERSION}/tmux-${TMUX_VERSION}.tar.gz /src/
RUN tar -xzf /src/tmux-${TMUX_VERSION}.tar.gz -C /src \
    && cd /src/tmux-${TMUX_VERSION} \
    && ./configure --enable-static --with-TERM=tmux-256color \
    && make -j"$(nproc)" \
    && strip tmux \
    && file tmux | grep -q 'statically linked' \
    && mkdir -p /out/terminfo \
    && for entry in x/xterm x/xterm-256color t/tmux t/tmux-256color s/screen s/screen-256color l/linux v/vt100 d/dumb; do \
         mkdir -p "/out/terminfo/${entry%/*}" && cp "/etc/terminfo/$entry" "/out/terminfo/$entry"; \
       done

# The Featherless CLI: the static binary npm publishes for Linux, pinned by
# version and checksum. The platform's featherless-cli tool installs it.
FROM ${BASE_IMAGE} AS cli-amd64
ADD --checksum=sha256:8f95934ab28e26ceb7caae4d4b2d1f2e2d2312f4d39f382defa518add8a89da9 \
    https://registry.npmjs.org/@featherlessai/gpu-cloud-cli-linux-x64/-/gpu-cloud-cli-linux-x64-0.2.1.tgz /cli.tgz

FROM ${BASE_IMAGE} AS cli-arm64
ADD --checksum=sha256:372498042cfadd698aabe6df27196ce919ee2d3a62e8f751b57f1b4f2d62660a \
    https://registry.npmjs.org/@featherlessai/gpu-cloud-cli-linux-arm64/-/gpu-cloud-cli-linux-arm64-0.2.1.tgz /cli.tgz

FROM cli-${TARGETARCH} AS cli
RUN apk add --no-cache file \
    && tar -xzf /cli.tgz -C / \
    && file /package/bin/featherless-cloud | grep -q 'statically linked'

# uv, for featherless-pip-install: astral's static musl build, pinned by version
# and checksum.
FROM ${BASE_IMAGE} AS uv-amd64
ADD --checksum=sha256:0161ae6528adaf5e9d4520bdbe8d55f88de35a3ee6e1ec2db6da9b0358e859f1 \
    https://github.com/astral-sh/uv/releases/download/0.13.12/uv-x86_64-unknown-linux-musl.tar.gz /uv.tar.gz

FROM ${BASE_IMAGE} AS uv-arm64
ADD --checksum=sha256:a7045ebd5c321a7682c7e4c0eb7e091ac5ce3596967323c5e408962197f34bfd \
    https://github.com/astral-sh/uv/releases/download/0.13.12/uv-aarch64-unknown-linux-musl.tar.gz /uv.tar.gz

FROM uv-${TARGETARCH} AS uv
RUN apk add --no-cache file \
    && mkdir /out \
    && tar -xzf /uv.tar.gz -C /out --strip-components=1 \
    && file /out/uv | grep -Eq 'static(ally|-pie) linked'

# Instances mount this image read-only at /run/featherless/init. Nothing in it
# may depend on the libraries of the image it is mounted into.
FROM scratch
LABEL org.opencontainers.image.source="https://github.com/featherless-ai/featherless-cloud-docker-hub" \
      org.opencontainers.image.description="Featherless Cloud instance init, mounted into instance containers"
COPY --from=tini /sbin/tini-static /tini
# featherless-init's interpreter, so it starts in images without a shell.
COPY --from=tini /bin/busybox.static /sh
# bin/ holds only tmux: it goes first on PATH in tmux panes and SSH sessions,
# so every tmux client matches the server's version.
COPY --from=tmux /src/tmux-3.8/tmux /bin/tmux
# Terminal definitions for images that ship none, read through TERMINFO_DIRS.
COPY --from=tmux /out/terminfo /terminfo
# Only the source the featherless-cli tool installs from; never on PATH.
COPY --from=cli /package/bin/featherless-cloud /cli/featherless-cloud
# Only for featherless-pip-install; never on PATH.
COPY --from=uv /out/uv /uv/uv
COPY --chmod=0755 featherless-init/featherless-init featherless-init/services featherless-init/tools /
# On PATH only for the tools' install and run commands.
COPY --chmod=0755 featherless-init/tools-bin/ /tools-bin/
COPY --chmod=0644 featherless-init/profile.d/ /profile.d/
COPY --chmod=0644 scripts/featherless-login-banner /banner
