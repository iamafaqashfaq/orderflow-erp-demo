# Verification log

The implementation is an original synthetic demo staged in a private GitHub repository. No public release was made, and no live ERP data was accessed. Test results are for the synthetic project only.

## Latest result: all CI jobs passed

[GitHub Actions · Verify demo #2](https://github.com/iamafaqashfaq/orderflow-erp-demo/actions/runs/52018816165) completed successfully against commit `ca0885bb4d2551eb34657f8080b48c3ecad556f0`. The code, tests and workflow in that commit are unchanged by this documentation-only update. Flutter SDK/package setup, static analysis, all seven Flutter tests (four API/model and three widget tests), and production `flutter build web` succeeded. The backend passed 16 tests (0 failed, 0 skipped) and the independent HTML preview smoke checks succeeded.

The Flutter widget tests exercise order selection/filtering, stale-version conflict recovery and the compact 390 × 844 header. The SDK reported informational Material import/style notices; CI also reported maintenance notices about older action runtimes. Wasm dry-run succeeded, but a production Wasm build was not requested. The normal JavaScript web build was produced by CI; it has not been browser-rendered end-to-end in this environment.

## Completed local checks

- Official .NET SDK 10.0.405 (runtime 10.0.16) installed locally. `dotnet test tests/OrderFlow.Tests.csproj` passed all **16 tests**, including state-transition matrix, invalid requests, SQLite persistence/re-open, concurrent updates, rollback, search/dashboard, and HTTP API responses. Dependencies were updated to current .NET 10 servicing packages; the second restore/test run reported no vulnerability warning.
- Live Kestrel HTTP check using a disposable SQLite DB: `/api/health` returned 200; dashboard returned 12 orders and 2 overdue; CORS allowed `http://localhost:8080`; Draft filter returned two orders; order ID 4 advanced from Draft v1 to Confirmed v2; repeating the obsolete version returned 409; detail retained the two timeline entries.
- Independent HTML preview: `node preview/smoke-test.cjs` passed initialization, search, selection, permitted transitions, cancellation restrictions, status filtering, cancellation, and reset. This tests JavaScript behavior using a lightweight DOM adapter, not full browser interaction.
- HTML preview screenshot generated through the official Chrome for Testing headless browser at 1440 × 1200 and visually inspected. The screenshot is labeled as an HTML preview, not a Flutter web build.
- Official Flutter stable 3.50.4 / Dart 3.14.4 SDK archive checksum matched the official archive metadata and the local SDK version was verified. Dart parser/formatter processed all four source/test files.

## Flutter execution status

Flutter package restore, static analysis, widget tests and production web compilation are tracked here separately to distinguish tests run from tests authored.

A first `flutter pub get` attempt stalled while resolving packages and was stopped. A second standard Dart package restore with the installed Flutter SDK succeeded from official pub.dev: 31 project dependencies downloaded, including http 1.7.0. The generated `frontend/pubspec.lock` is included.

Direct Dart analyzer successfully checked the final frontend code with **zero errors and zero warnings**. Exactly two informational diagnostics remain: `deprecated_member_use` for the compatibility `flutter/material.dart` imports in the app and widget test; the SDK still supports these imports. The README and CI allow informational notices without ignoring any errors or warnings.

The original Dart `OrderApi` client passed a standalone real HTTP integration run with the compiled ASP.NET Core/SQLite backend and a fresh disposable database: 12 total orders, 2 drafts, order 4 detail Draft/version 1, successful transition Confirmed/version 2 and timeline, and stale-version 409. The reproducible smoke script is included in `frontend/tool/api_smoke.dart`; see the frontend README.

The normal `flutter test` wrapper stalled before test execution and was stopped. A separate bounded Flutter test invocation reached a 90-second timeout (exit 124), reporting “Failed to update packages.” The subsequent build command did not run. At that local stage the six Flutter tests and compilation had not run; the later successful GitHub Actions verification above supersedes that limitation for the tests and web compilation, not full browser rendering. The independent HTML screenshot is not a rendering of the Flutter build.

## GitHub Actions verification

Manual **Verify demo #1** (private repository, commit `4a040d6`) successfully restored the pinned Flutter SDK and packages and completed static analysis. The API job passed 16 tests, the HTML-preview job passed its smoke checks, and four Dart API/model tests passed. Both widget tests detected the same horizontal overflow in the sidebar logo; web compilation was therefore skipped. The logo and compact header have been adjusted to constrain and scale the brand text; a second bounded, manually requested run verified the fix (see latest result above).

Local Dart analysis after the logo fix and new 390px viewport regression test completed with zero errors and zero warnings; five informational diagnostics remain (Material compatibility imports and CLI smoke-script style notices).
