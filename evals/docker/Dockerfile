# syntax=docker/dockerfile:1
# =============================================================================
# t-stack Clean Skill Evaluation Runner Image
# =============================================================================
# Targets:
#   - bare : Minimal clean Linux environment (git, python3, rg, jq + selected CLIs)
#            No worktrunk, graphify, or headroom — ideal for fallback & isolation tests.
#   - full : Extends bare with uv, graphifyy, headroom-ai (and optional worktrunk).
#
# Build examples:
#   # All 3 CLIs (bare profile)
#   docker build --target bare -t tstack-eval:bare -f evals/docker/Dockerfile .
#
#   # Single CLI only (fast, lightweight — skips Node.js when only agy is requested)
#   docker build --target bare --build-arg CLIS=agy -t tstack-eval:bare-agy -f evals/docker/Dockerfile .
#   docker build --target bare --build-arg CLIS=claude -t tstack-eval:bare-claude -f evals/docker/Dockerfile .
#   docker build --target bare --build-arg CLIS=codex -t tstack-eval:bare-codex -f evals/docker/Dockerfile .
# =============================================================================

FROM ubuntu:24.04 AS bare

ARG CLIS="agy,claude,codex"
ARG NODE_MAJOR="22"

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=UTC

# 1. Minimal OS dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
      bash \
      ca-certificates \
      curl \
      git \
      gnupg \
      jq \
      python3 \
      python3-yaml \
      ripgrep \
      unzip \
    && rm -rf /var/lib/apt/lists/*

# 2. Install Node.js + Claude/Codex CLIs only if requested in CLIS
RUN set -eux; \
    need_node=0; \
    case ",${CLIS}," in \
      *,claude,*|*,codex,*) need_node=1 ;; \
    esac; \
    if [ "$need_node" -eq 1 ]; then \
      mkdir -p /etc/apt/keyrings; \
      curl -fsSL "https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key" \
        | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg; \
      echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" \
        > /etc/apt/sources.list.d/nodesource.list; \
      apt-get update && apt-get install -y --no-install-recommends nodejs; \
      rm -rf /var/lib/apt/lists/*; \
      case ",${CLIS}," in *,claude,*) npm install -g @anthropic-ai/claude-code ;; esac; \
      case ",${CLIS}," in *,codex,*)  npm install -g @openai/codex ;; esac; \
      npm cache clean --force; \
    fi

# 3. Create clean non-root user (zero global configs/skills/MCPs)
RUN useradd -m -s /bin/bash tester \
    && mkdir -p /work /results /auth-store \
    && chown -R tester:tester /work /results /auth-store

USER tester
WORKDIR /work
ENV HOME=/home/tester
ENV PATH="/home/tester/.local/bin:/home/tester/.cargo/bin:${PATH}"

# 4. Install AGY CLI as non-root user if requested in CLIS
RUN set -eux; \
    case ",${CLIS}," in \
      *,agy,*) \
        curl -fsSL https://antigravity.google/cli/install.sh | bash; \
        agy --version || true ;; \
    esac

# Clean default git identity for disposable sandbox repos
RUN git config --global user.name "Tstack Eval" \
    && git config --global user.email "eval@tstack.local" \
    && git config --global init.defaultBranch main

COPY --chown=tester:tester evals/docker/entrypoint.sh /usr/local/bin/tstack-eval-entrypoint.sh
RUN chmod +x /usr/local/bin/tstack-eval-entrypoint.sh

ENTRYPOINT ["/usr/local/bin/tstack-eval-entrypoint.sh"]
CMD ["--help"]

# =============================================================================
# FULL PROFILE (adds uv + graphifyy + headroom-ai + optional worktrunk)
# =============================================================================
FROM bare AS full

ARG INSTALL_WORKTRUNK="0"

# Install uv + Python tools (graphify, headroom)
RUN set -eux; \
    curl -LsSf https://astral.sh/uv/install.sh | sh; \
    uv tool install graphifyy; \
    uv tool install headroom-ai

# Optional Worktrunk (set --build-arg INSTALL_WORKTRUNK=1 if rust/cargo build is desired)
USER root
RUN set -eux; \
    if [ "${INSTALL_WORKTRUNK}" = "1" ]; then \
      apt-get update && apt-get install -y --no-install-recommends build-essential pkg-config libssl-dev; \
      rm -rf /var/lib/apt/lists/*; \
      su - tester -c 'curl --proto "=https" --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y && ~/.cargo/bin/cargo install worktrunk'; \
    fi
USER tester
