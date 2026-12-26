# OrderFlow frontend

Original Flutter Material 3 dashboard for the OrderFlow synthetic order management API.

## Run

From this directory after starting the backend on port 5080:

```sh
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run -d chrome --web-port 8080 --dart-define=API_BASE_URL=http://localhost:5080
```

The compiled web build can also be served by a static HTTP server on port 8080:

```sh
flutter build web --dart-define=API_BASE_URL=http://localhost:5080
python3 -m http.server 8080 --directory build/web
```

The API must permit the frontend origin through CORS. The local API base URL is a compile-time configuration, not a credential. To use another origin in deployment, supply the corresponding API base URL and configure the backend's allowed origins.

In the interface, filter by any state, search for an order, and select its detail to see the server-supplied available actions, timeline, and optimistic-concurrency version. Successful transitions refresh the filtered orders and dashboard. Conflicts display an explanation and fetch the latest order version before any subsequent action. Cancellation requires confirmation.

All records in this project and its tests are fictional.

Flutter 3.50.4 continues to support Material APIs but reports an informational deprecation for the framework Material import. This demo intentionally uses that compatibility API.

## Real API client smoke check

In addition to the Flutter tests, run the standalone Dart HTTP client against a **fresh disposable demo database only**; it deliberately transitions seeded order 4 from Draft to Confirmed and verifies the stale-version conflict. Do not point it at production or an existing demo database.

From the repository root, in one terminal, launch the API with a fresh SQLite path (the environment variable below uses Unix shell syntax):

```sh
OrderFlow__DatabasePath="$(mktemp -d)/smoke.db" dotnet run --project backend/OrderFlow.Api.csproj --urls http://localhost:5080
```

In a second terminal, after the API is ready:

```sh
cd frontend
flutter pub get
dart run tool/api_smoke.dart
```

In isolated execution environments, both processes may need to run in the same shell/network namespace; start the API as a background process and stop it afterward. All test mutations affect the disposable synthetic database only. The script checks 12 seeded orders, two drafts, the initial state/version of order 4, a successful transition and timeline, and stale-version HTTP 409.
