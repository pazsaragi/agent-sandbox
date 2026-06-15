# agent-sandbox

Secure Docker sandbox for running a Claude Code agent against AWS Bedrock.
The agent's shell tools cannot make arbitrary network calls — all egress is
funnelled through a Squid proxy that whitelists only Bedrock endpoints.

## Architecture

```
┌──────────────────────────────────────────────────────────┐
│  agent_internal (172.28.0.0/24)  — internal: true        │
│                                                          │
│  ┌─────────────────┐        ┌────────────────────────┐  │
│  │  claude_agent   │──────▶ │     squid_proxy        │  │
│  │  (UID 1000)     │ :3128  │  (172.28.0.2)          │  │
│  │  172.28.0.3     │        └──────────┬─────────────┘  │
│  └─────────────────┘                   │                 │
│         iptables: only                 │ proxy_external  │
│         squid:3128 allowed             │ (internet)      │
└──────────────────────────────────────-─┼─────────────────┘
                                         │
                                         ▼
                              *.bedrock*.amazonaws.com
                              *.sts.amazonaws.com
                              (all else: DENIED by Squid)
```

**Two layers of enforcement:**

| Layer | Mechanism | What it blocks |
|---|---|---|
| Kernel | iptables `--uid-owner 1000` in OUTPUT chain | Any direct TCP/UDP from agent user, even if proxy env vars are bypassed |
| Application | Squid ACL allowlist | Any destination not in the Bedrock/STS domain list |

Claude runs as non-root `agent` (UID 1000). The entrypoint installs iptables
rules as root, then `exec gosu agent` irreversibly drops privileges before
starting Claude.

## Quick start

```bash
# 1. Copy and fill in credentials
cp .env.example .env
# Edit .env with real AWS STS temporary credentials

# 2. Build and run
docker compose up --build

# 3. Drop into the agent container interactively
docker compose exec -u agent claude_agent claude
```

## Getting temporary credentials

```bash
aws sts assume-role \
  --role-arn arn:aws:iam::ACCOUNT:role/BedrockAgentRole \
  --role-session-name agent-sandbox \
  --duration-seconds 3600 \
  | jq -r '
      "AWS_ACCESS_KEY_ID=" + .Credentials.AccessKeyId,
      "AWS_SECRET_ACCESS_KEY=" + .Credentials.SecretAccessKey,
      "AWS_SESSION_TOKEN=" + .Credentials.SessionToken
    '
```

Paste the output into `.env`.

## Bedrock IAM policy (minimum)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "bedrock:InvokeModel",
        "bedrock:InvokeModelWithResponseStream"
      ],
      "Resource": "arn:aws:bedrock:*::foundation-model/anthropic.*"
    }
  ]
}
```

## Corporate proxy

If your environment requires an upstream proxy:

1. Uncomment the `cache_peer` block in `squid/squid.conf`.
2. Set `CORP_PROXY_HOST` / `CORP_PROXY_PORT` in `.env`.

## Verifying the firewall rules

```bash
# Inside the claude container (as root, before gosu drops privileges)
docker compose exec claude_agent iptables -L OUTPUT -n --line-numbers

# Confirm the agent user cannot reach the internet directly
docker compose exec -u agent claude_agent \
  curl --max-time 5 https://example.com  # should fail (dropped by iptables)

# Confirm the proxy path works
docker compose exec -u agent claude_agent \
  curl --proxy http://172.28.0.2:3128 --max-time 5 \
  https://bedrock-runtime.us-east-1.amazonaws.com/  # should get 403/200, not timeout
```

## File layout

```
.
├── docker-compose.yml
├── .env.example
├── .gitignore
├── squid/
│   ├── Dockerfile
│   └── squid.conf          # Bedrock allowlist, everything else denied
├── claude/
│   ├── Dockerfile          # Claude Code CLI + AWS CLI, non-root agent user
│   └── entrypoint.sh       # iptables setup → gosu agent
└── workspace/              # bind-mounted into the container (gitignored)
```
