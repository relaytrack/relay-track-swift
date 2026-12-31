# Troubleshooting

- **Invalid configuration:** copy the public application UUID from the intended
  workspace. The SDK sets the service address itself. The origin and the base URLs
  of your referral links must match exactly.
  Never use an admin key. Reinitialization with a different config is rejected.
- **Universal Link stays in browser:** verify the exact app-specific HTTPS host,
  AASA, signed Associated Domains and lifecycle forwarding. SDK allowlisting does
  not provision DNS, signing or OS association.
- **Deferred referral absent:** iOS needs the user's explicit paste after the
  referral handoff. Never poll the clipboard. Expired, duplicate, conflicting or
  unrelated evidence cannot replace an already finalized backend decision.
- **First installation not visible:** check installationReported and pending count,
  network, correct workspace/app and host foreground lifecycle. Initialization can
  succeed locally while offline. Accepted link evidence is not attributed success.
- **Queue pending/exhausted:** restore connectivity, foreground the host and call
  retryPending. Retry is bounded. blocked/backend rejection needs configuration or
  operator correction, not continuous retries or clearing identity.
- **RevenueCat not associated** — Confirm the mode was configured before the first
  installation report. In mobile mode, finish referral recovery and login before
  preparation. Keep the same customer through purchase. In backend mode, verify
  both server-side bindings. Check the initial webhook in the correct environment.
- **Customer already assigned** — The current account cannot take over another
  customer's referral. Allow checkout and avoid automatic retries for this conflict.
- **Storage failure:** retain evidence for investigation; do not silently delete
  app storage or generate another identity. Share safe error codes only.
