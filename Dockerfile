# syntax=docker/dockerfile:1
# T3 Code server + Claude Code for t3.korroni.com (manifests: gwbischof/kube prod/t3code).
# Installs T3's released binary (T3_VERSION) rather than building the monorepo.
# Built with `context: scripts`, for install.sh.
FROM node:24-bookworm-slim

# korroni-sync.yml rewrites this line when it merges a new upstream stable release.
ARG T3_VERSION=0.1.14
ARG CLAUDE_CODE_VERSION=latest

# git for T3's source control; procps and lsof for its port discovery and terminals.
RUN apt-get update \
  && apt-get install -y --no-install-recommends \
    ca-certificates curl git openssh-client procps lsof \
  && rm -rf /var/lib/apt/lists/*

# Installed outside HOME, which is a volume at runtime and would hide it.
# install.sh checks the archive against the release's SHA256SUMS.
COPY install.sh /tmp/install.sh
RUN T3CODE_HOME=/opt/t3 T3CODE_INSTALL_BIN_DIR=/usr/local/bin T3CODE_VERSION=${T3_VERSION} \
    sh /tmp/install.sh \
  && rm /tmp/install.sh \
  && chmod -R a+rX /opt/t3 \
  && t3 --version

RUN npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION} \
  && npm cache clean --force \
  && claude --version

# Defaults only (locked: false), so a thread can still be switched to another mode.
# T3 refuses to start on an unknown key, so the build checks the policy first.
COPY <<'EOF' /etc/t3code/policy.json
{
  "schemaVersion": 1,
  "organization": "korroni",
  "settings": {
    "defaultRuntimeMode": { "value": "approval-required", "locked": false }
  },
  "limits": {
    "connect": false,
    "telemetry": false,
    "updates": { "mode": "off" }
  }
}
EOF
RUN t3 policy check /etc/t3code/policy.json

RUN useradd --uid 1001 --user-group --create-home --shell /bin/bash t3

ENV HOME=/home/t3 \
    SHELL=/bin/bash \
    CLAUDE_CONFIG_DIR=/home/t3/.claude \
    DISABLE_AUTOUPDATER=1 \
    T3CODE_TELEMETRY_ENABLED=false \
    DO_NOT_TRACK=1

USER 1001
# The checks above ran as root; this catches files the runtime user can't execute.
RUN t3 --version && claude --version
WORKDIR /home/t3/workspace
EXPOSE 3773
CMD ["t3", "serve", "--host", "0.0.0.0", "--port", "3773", "--base-dir", "/home/t3/.t3"]
