FROM ubuntu:22.04

# ---- System dependencies ------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        iptables \
        iproute2 \
        iptables-persistent \
        jq \
        nodejs \
        npm \
        python3 \
        python3-pip \
        unzip \
        gosu \
    && rm -rf /var/lib/apt/lists/*

# AWS CLI v2 (for sts get-caller-identity and credential helpers)
RUN curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip \
    && unzip -q /tmp/awscliv2.zip -d /tmp \
    && /tmp/aws/install \
    && rm -rf /tmp/awscliv2.zip /tmp/aws

# Claude Code CLI
RUN npm install -g @anthropic-ai/claude-code

# ---- Non-root user ------------------------------------------------------
# UID 1000, no sudo, no special groups
RUN useradd -m -s /bin/bash -u 1000 -g users agent

# ---- Workspace ----------------------------------------------------------
RUN mkdir -p /home/agent/workspace \
    && chown agent:users /home/agent/workspace

# ---- Entrypoint ---------------------------------------------------------
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

WORKDIR /home/agent/workspace

# Container starts as root so the entrypoint can set iptables rules,
# then drops to agent via gosu.
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["claude"]
