---
posthog-roblox: patch
---

Decode feature flag payloads that arrive as JSON strings, so `GetFeatureFlag(...).payload` and `GetFeatureFlagPayload` return the decoded value.
