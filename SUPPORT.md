# Version and support policy

This guide covers **RelayTrack 1.1.4** for Swift Package Manager.
For integration questions or private security reports, contact
[support@therelaytrack.com](mailto:support@therelaytrack.com). Include SDK
and iOS versions and sanitized error codes. Omit credentials, customer IDs
and raw referral links.

After 1.0, MAJOR means breaking public API changes, MINOR backward-compatible
functionality, and PATCH backward-compatible fixes. Before 1.0, a 0.x MINOR may
contain carefully documented breaking changes, avoided whenever practical. PATCH
releases preserve the documented public contract. Any break requires migration
notes, examples and regression coverage. Pin a reviewed version and read release
notes before upgrading. No silent storage/identity migration is promised.

Supported baseline is Swift 5.9 and iOS 15.1 or later. The system paste control
requires iOS 16. On iOS 15 the recovery view uses explicit manual submission.
macOS is a SwiftPM test host only. RevenueCat is an optional host dependency.

Use your public application UUID; the SDK connects to `https://api.therelaytrack.com`
by default. The service endpoint is fixed. SDK installation does not grant access to the hosted service; workspace access and
subscription terms continue to apply alongside the proprietary
[Relay Track SDK License Agreement](LICENSE). The license permits authorized app
embedding/distribution and integration/security inspection, not standalone resale
or competing-platform reuse. Third-party licenses remain separate. The Company-approved
agreement is effective November 16, 2026; it does not
promise additional support or service availability.
