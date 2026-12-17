# Chatify Engineering Standards and Refactoring Plan

This is the contributor guide for a gradual, behavior-preserving refactor of the Flutter client and Node.js API. Do not perform a single massive rewrite: extract one boundary at a time, preserve API/storage contracts, and keep each step independently testable.

## Current source observations

- `mobile/lib/main.dart` is now the app composition root; large screen families live in feature-owned presentation part files, while the API client and pure domain helpers live in independent `core/` and `features/` libraries.
- `server/src/index.js` composes the Express/Socket.IO process and workers; Mongoose model creation lives in `server/src/models.js`, authentication routes in `server/src/auth-routes.js`, and business, school and billing routes in feature modules.
- School dashboard summary and operations reads were sequential despite being independent.
- Successful sign-in waited for device encryption-key provisioning and push-notification setup before notifying the UI.

Existing foundations to preserve include Provider state management, a dedicated API client, Flutter Secure Storage, account-scoped private caches, Socket.IO, MongoDB indexes and cursor pagination, server-side authorization, idempotency controls and automated tests.

## Target Flutter layout

```text
mobile/lib/
  app/                 # app composition, navigation, theme, dependency injection
  core/                # networking, errors, config, storage, shared UI
  features/
    auth/{data,domain,presentation}/
    conversations/{data,domain,presentation}/
    contacts/{data,domain,presentation}/
    memories/{data,domain,presentation}/
    payments/{data,domain,presentation}/
    schools/{data,domain,presentation}/
    business/{data,domain,presentation}/
    profile/ notifications/ calls/ sparks/
  security/            # message encryption and key management
  main.dart            # app composition root and temporary part-library boundary
```

Keep widgets focused on rendering and forwarding user actions. ViewModels/ChangeNotifiers own presentation state. Repositories own feature data and abstract API/cache sources. Services wrap external systems. Add domain/use-case classes only for complex or repeated business rules. Inject dependencies rather than relying on hidden global state.

## Target Node.js layout

```text
server/src/
  index.js             # process entry point only
  app.js               # express/socket composition
  config/ middleware/ infrastructure/
  modules/
    auth/              # routes, controller, service, repository, validation
    conversations/ messages/ contacts/ memories/
    payments/ schools/ business/ admin/
  jobs/                # notification, expiry and reconciliation workers
  shared/              # errors, validation, pagination, logging
```

Routes validate and delegate. Controllers translate HTTP requests/responses. Services contain business rules. Repositories own database queries. Keep authorization server-side, callback processing idempotent, background jobs bounded, and logs free of secrets or private message content.

## Performance standards

- Establish measurements before optimization: cold start, time to first usable screen, route transition time, API p50/p95, MongoDB slow queries, event-loop delay and Flutter frame build/raster time.
- Do not perform expensive work in Flutter `build()` methods. Split widgets by responsibility and localize state updates.
- Use lazy lists, bounded cursor pagination, debounced search, request coalescing and stale-request guards.
- Show safe cached data immediately and refresh in the background. Keep the existing screen visible during refresh rather than replacing it with a blocking full-screen spinner.
- Run independent requests concurrently; preserve order when later calls depend on authorization or earlier results.
- Defer optional work such as push registration and key provisioning until after the first usable screen.
- In Node.js, keep event-loop callbacks short, bound payloads and loops, avoid synchronous CPU-heavy work, use projections and `lean()` for read-only Mongoose queries, and verify indexes with query plans.
- Cache only with explicit freshness, account isolation and invalidation rules. Never leak private cached data across accounts.

## Authentication and remembered login

- Remember the email only when the user opts in; allow the user to turn this off.
- Use Android/iOS system password-manager autofill for password saving and filling. Chatify must not create a custom plaintext password store.
- Store revocable session/refresh credentials in platform-backed secure storage (Android Keystore / iOS Keychain).
- Never store account passwords in SharedPreferences, ordinary files, logs, analytics or recoverable backend fields.
- Keep server-side password hashing, rate limits, generic invalid-credential responses, session revocation, logout invalidation and reauthentication for sensitive operations.
- Clear session material and private account caches on logout or account switch.

## Testing gates

- Unit-test validators, services, repositories and state models.
- Widget-test loading, empty, error, retry, cached-refresh and navigation states.
- API-test authorization, validation, pagination, rate limits, idempotency and provider callback verification.
- Run tests against isolated databases only; never use production data for acceptance tests.
- Run `flutter analyze`, `flutter test`, `npm test` and `npm run lint` for relevant changes.
- Profile release/profile builds on representative lower-end devices; do not use debug timings as performance evidence.
- Do not build or publish APKs until the final mobile release step.

## Completed in this refactoring phase

- Extracted the HTTP client, account-scoped secure cache, request coalescing and API exception into `mobile/lib/core/network/api.dart`; `main.dart` re-exports the public client symbols to preserve existing imports.
- Split Spark UI, app state, admin, school, home, payments, chat, profile, public storefront, business hub, merchant POS and enterprise screens into feature-owned presentation files. They currently use Dart `part of` to preserve existing private library access while moving code out of the 21k-line entrypoint.
- Extracted conversation merge/reply/peer-name helpers, payment reconciliation helpers and local-only memory candidate extraction into feature-domain modules with focused unit tests.
- Extracted Mongoose schema/model registration into `server/src/models.js` and registration, login, email verification, password recovery, logout and password-change routes into `server/src/auth-routes.js`, both with explicit dependency injection and focused tests.
- Kept passwords out of application preferences; the optional remembered-email store and native platform autofill remain separate.
- Kept independent dashboard reads concurrent and post-login optional setup work asynchronous.

## Follow-up architecture work

1. Replace the temporary Dart part-library boundary with independent feature libraries as explicit view-model/repository interfaces are introduced; do not duplicate private state or change navigation contracts in one sweep.
2. Continue extracting the remaining core/admin REST route groups and background worker orchestration from the Node.js composition root.
3. Optimize only measured slow endpoints and database queries; add regression checks for latency-sensitive paths.
4. Profile release/profile builds on representative devices and document measured before/after results.

Do not combine large file moves, API redesign, database migration and UI redesign in one change.

## Research references

- Flutter architecture: https://docs.flutter.dev/app-architecture/recommendations
- Flutter performance: https://docs.flutter.dev/perf/best-practices
- Node.js profiling: https://nodejs.org/learn/getting-started/profiling
- Node.js event loop: https://nodejs.org/en/learn/asynchronous-work/dont-block-the-event-loop
- OWASP mobile security: https://cheatsheetseries.owasp.org/cheatsheets/Mobile_Application_Security_Cheat_Sheet.html
- OWASP password storage: https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html
- OWASP session management: https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html