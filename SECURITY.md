# Security Policy

## Reporting a vulnerability

Please do not open a public issue for a vulnerability that could expose credentials, OAuth tokens, email data, recordings, or local repository contents. Contact the repository maintainer privately through the security-reporting channel configured for your GitHub repository.

Include the affected version, reproduction steps, impact, and any suggested mitigation. Avoid attaching real credentials or private research data.

## Security boundaries

- Secrets are stored through macOS Keychain under `org.researchworkbench.app`.
- The JSON workspace stores secret metadata only.
- Outlook tokens remain in Keychain.
- Git inspection is read-only.
- Codex allowance parsing is limited to `token_count` events under `~/.codex/sessions` and does not read `auth.json`.
- The project does not operate a backend or analytics service.
