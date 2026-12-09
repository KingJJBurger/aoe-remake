# syntax=docker/dockerfile:1.7

FROM rust:1-slim-bookworm AS builder

WORKDIR /src

RUN apt-get update && apt-get install -y --no-install-recommends \
    pkg-config \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Copy workspace manifests & source
COPY Cargo.toml Cargo.lock ./
COPY crates/ ./crates/

# Build only the standalone dedicated server binary (no Godot deps)
RUN cargo build --release --locked -p aoe-server \
    && strip /src/target/release/aoe-server

FROM debian:bookworm-slim AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --uid 10001 --create-home --shell /usr/sbin/nologin aoe \
    && mkdir -p /data/replays \
    && chown -R aoe:aoe /data

COPY --from=builder /src/target/release/aoe-server /usr/local/bin/aoe-server

USER aoe
WORKDIR /data

ENV AOE_BIND_ADDR=0.0.0.0:7777 \
    AOE_DB_PATH=/data/aoe.db \
    AOE_REPLAY_DIR=/data/replays \
    AOE_TURN_INTERVAL_MS=100 \
    RUST_LOG=aoe_server=info,tower_http=info

EXPOSE 7777
VOLUME ["/data"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:7777/health || exit 1

ENTRYPOINT ["/usr/local/bin/aoe-server"]
