# Changelog

## 1.1.4

- Initialize the native iOS SDK with your public application UUID.
- Handle Universal Links and offer user-initiated referral recovery with
  `RelayReferralRecovery`, including a manual fallback for iOS 15.
- Retain installation identity, retry pending evidence and check delivery status
  across launches.
- Prepare subscription attribution with the optional `RelayRevenueCatPreparation`
  helper. It checks the active customer before attaching a referral and
  distinguishes an existing assignment from other request failures.
- Include a privacy manifest and a [Swift integration example](Examples/Quickstart.swift).
