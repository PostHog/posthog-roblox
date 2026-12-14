# posthog-roblox

## 0.3.2 — 2026-12-14

### Patch changes

- [2109786](https://github.com/posthog/posthog-roblox/commit/21097866511371a0dcb4bfde21d52e315e38a277) Document how the Wally publish token is created. — Thanks @marandaneto!

## 0.3.1 — 2026-12-01

### Patch changes

- [c5eb9e8](https://github.com/posthog/posthog-roblox/commit/c5eb9e86ce43a8d6708e53e8006dfb1fd04a2fdc) Only clear cached feature flags when a `/flags` response's `quotaLimited` list contains `feature_flags`. The list names every resource whose quota is spent, so a response limited only on `recordings` used to wipe all flags. — Thanks @marandaneto!

## 0.3.0 — 2026-12-01

### Minor changes

- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Add an `onFeatureFlagsLoaded` config callback that runs each time a subject's feature flag request finishes. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Add `IsOptedOut` to read a subject's opt-out state. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Add `ResetPersonPropertiesForFlags` and `ResetGroupPropertiesForFlags` to clear the properties sent with feature flag requests. — Thanks @charlesvien!

### Patch changes

- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) `OptOut` now also drops the subject's events that are still queued. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Add `$exception_personURL` to `$exception` events that have a person profile. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Start a new session once the current one is more than 24 hours old, for players and for the server. — Thanks @charlesvien!
- [5d6ecb1](https://github.com/posthog/posthog-roblox/commit/5d6ecb177eeab9de38a8c434a7619b4fb7dd7e7a) Drop a feature flag's previous payload and details when a response with `errorsWhileComputingFlags` updates the flag without them. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Cap `$exception` stack traces at 50 frames. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Send the OS as `$os_name` in feature flag requests, matching the other PostHog SDKs. It was sent as `$os`. — Thanks @charlesvien!
- [15088b2](https://github.com/posthog/posthog-roblox/commit/15088b2e1399b870de6cc921965f387fc2cfb3cd) Drop `NaN` and infinite event property values instead of sending them as strings. — Thanks @charlesvien!
- [5d6ecb1](https://github.com/posthog/posthog-roblox/commit/5d6ecb177eeab9de38a8c434a7619b4fb7dd7e7a) Ignore a feature flag response that arrives after a newer reload for the same subject has already been applied. — Thanks @charlesvien!
- [5d6ecb1](https://github.com/posthog/posthog-roblox/commit/5d6ecb177eeab9de38a8c434a7619b4fb7dd7e7a) Decode feature flag payloads that arrive as JSON strings, so `GetFeatureFlag(...).payload` and `GetFeatureFlagPayload` return the decoded value. — Thanks @charlesvien!

## 0.2.2 — 2026-11-13

### Patch changes

- [8350029](https://github.com/posthog/posthog-roblox/commit/8350029f98984916b722628f5e064be3f0bd947b) Exclude failed detailed feature flags and their flat mirrors from cached values and payloads. Honor caller defaults and report failed-read diagnostics, preserving successful cached values only on response-wide errored refreshes. — Thanks @marandaneto for your first contribution 🎉!

## 0.2.1 — 2026-11-04

### Patch changes

- [64afc29](https://github.com/posthog/posthog-roblox/commit/64afc2962f7b7d47242803b40d8fa4c95d70450a) Clear cached feature flags that are missing from an error-free `/flags` response, so a flag disabled in PostHog falls back to the default after `ReloadFeatureFlags` instead of keeping its last value. Responses with `errorsWhileComputingFlags` are still merged: flags marked as failed or missing from the response keep their previous value. — Thanks @LucasAIBuilder for your first contribution 🎉!

## 0.2.0 — 2026-10-15

### Minor changes

- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) Rename the `apiKey` config option to `projectToken` to match the cross-SDK setup spec. `apiKey` is still accepted as a deprecated alias and logs a warning; it will be removed in 1.0. — Thanks @charlesvien!
- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) Retry feature flag requests after network errors and 502 or 504 responses, with backoff starting at 300ms. Add the `featureFlagRequestMaxRetries` config option (default 1, `0` disables retries). — Thanks @charlesvien!
- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) Add a `beforeSend` config callback that can modify or drop every fully built event before it is queued. If the callback errors, the event is dropped. — Thanks @charlesvien!
- [2ea9000](https://github.com/posthog/posthog-roblox/commit/2ea9000e51056db8885d791f348e89e22c822466) `CaptureException` (server and client) now accepts a structured `{ type?, message, trace? }` error in addition to a message string, so exceptions can carry a custom `$exception_type`. Manual client exceptions are now reported as handled. — Thanks @charlesvien!
- [2ea9000](https://github.com/posthog/posthog-roblox/commit/2ea9000e51056db8885d791f348e89e22c822466) Export `Subject` and `ExceptionInput` types, annotate every server method signature with them and document how to use stable external ids alongside players. — Thanks @charlesvien!
- [2ea9000](https://github.com/posthog/posthog-roblox/commit/2ea9000e51056db8885d791f348e89e22c822466) Rename the `enableClientRelay` config option to `allowClientEvents` to make its scope clear: it only gates whether the server accepts events relayed from clients, never server-side capture. `enableClientRelay` is still accepted as a deprecated alias and logs a warning; it will be removed in 1.0. — Thanks @charlesvien!

### Patch changes

- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) Retry event batches that receive a 408 or 429 response instead of dropping them. — Thanks @charlesvien!
- [2ea9000](https://github.com/posthog/posthog-roblox/commit/2ea9000e51056db8885d791f348e89e22c822466) Migrate release tooling from JS changesets to sampo. Contributing no longer requires a JavaScript toolchain. — Thanks @charlesvien!
- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) Remove only the events that were actually sent after a flush. Previously, events captured while a full queue was flushing could be evicted and the wrong events removed, losing them. — Thanks @charlesvien!
- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) `Init` now logs a warning and skips setup instead of raising when `projectToken` is missing or blank, so a place without a token no longer breaks the server script. — Thanks @charlesvien!
- [77df0da](https://github.com/posthog/posthog-roblox/commit/77df0da893d0ec199bdf63600a16a80f1ef456b6) Drop a single event that the server rejects as too large (413) instead of retrying it forever and blocking the queue, and shrink the batch size from the rejected batch rather than the configured maximum. — Thanks @charlesvien!

## 0.1.7

### Patch Changes

- b4c3aab: Fix the release workflow so merging a changeset publishes to Wally without a GitHub App.

## 0.1.6

### Patch Changes

- Migrate versioning and release automation to changesets.

## 0.1.5

- Beta release.
