# Swift SDK privacy and data use

Relay Track sends an application-scoped random installation UUID, platform,
optional app version, SDK version and deterministic referral evidence to
`https://api.therelaytrack.com`. Evidence contains a click token or a link code
and event UUID. Service infrastructure also sees normal network metadata.

The SDK saves the installation identity, delivery status, timestamps, retry
counters, bounded duplicate hashes and pending evidence in the app sandbox,
excluded from backup. Up to eight pending entries are retained for retry.
Entries older than 30 days expire when processed. Server eligibility may end
earlier. Cached attribution contains the attribution ID, method and time.
Deleting app data normally starts a new identity.

The SDK does not use IDFA, IDFV, fingerprinting, location, contacts or silent
clipboard polling. Recovery requires a user gesture. Unrelated input is
rejected locally. Keep raw links and tokens out of diagnostics and analytics.

The bundled privacy manifest declares linked installation identifiers and
product interactions for app functionality. Hosts remain responsible for their
consent flow, store disclosures, retention and any separate analytics or billing
providers. The SDK does not initiate purchases or calculate commissions.

## Optional mobile purchase attribution

When enabled before the first report, Relay Track generates an installation
credential, saves it locally and registers its hash. A reference lookup sends the
credential, installation UUID and a SHA-256 hash of the RevenueCat App User ID to
Relay Track. Preparation holds the active ID in memory during lookup and caches
the last successful or conflicting customer's hash in memory for deduplication.
The supplied setter passes the opaque `relay_referral` attribute to RevenueCat.
Relay Track verifies the webhook against the original referral and customer.
Keep all of these identifiers out of logs. Never embed server credentials.
