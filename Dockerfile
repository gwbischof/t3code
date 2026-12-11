# syntax=docker/dockerfile:1
# T3 Code server + Claude Code for t3.korroni.com (manifests: gwbischof/kube prod/t3code).
# Installs T3's released binary (T3_VERSION) rather than building the monorepo.
# Built with `context: scripts`, for install.sh.
FROM node:24-bookworm-slim

# korroni-sync.yml rewrites both lines: T3 on a new upstream stable release, Claude Code on a new npm
# release. The image's /usr/local is read-only at runtime, so T3's in-app "Update" can't do this.
ARG T3_VERSION=0.1.15
ARG CLAUDE_CODE_VERSION=2.1.341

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

# Supervised is a default only (locked: false). The limits turn off T3 Connect and the
# features that open the public server wider: the localhost preview tunnel and webhook tasks.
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
    "updates": { "mode": "off" },
    "previewTunnel": false,
    "webhookTasks": false,
    "browserCookieImport": false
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
# t3 serve prints a 5-minute admin pairing token (plain and in a QR code) on every start,
# and the cluster ships pod logs to Loki, so those lines are dropped. exec keeps t3 as PID 1.
# Alternation, not a [...] class: in a C locale a class would match single UTF-8 bytes.
CMD ["bash", "-c", "exec t3 serve --host 0.0.0.0 --port 3773 --base-dir /home/t3/.t3 > >(exec grep --line-buffered -vE '^(Token|Pairing URL|App link): |pairingUrl: |#token=|█|▀|▄') 2>&1"]
