# OrderFlow · ERP Lifecycle Demo

A focused manufacturing-order workflow demo: follow an order from draft to shipment, track due dates and workload, and enforce valid state changes across a Flutter web client and ASP.NET Core REST API with relational persistence.

**Independent portfolio project.** All customer names, products, order IDs and records are fictional. This project contains no employer data, proprietary schemas, credentials, or integration endpoints. It is not production ERP software.

## Highlights

- Dashboard totals and overdue counts, searchable order list and lifecycle filters.
- Order detail, chronological timeline, and only valid next-state actions.
- ASP.NET Core JSON API validates transitions and rejects stale updates with an expected-version check.
- Relational SQLite persistence with an accessible local development workflow.
- Flutter/Dart web app, API and domain tests, and a verification workflow in GitHub Actions.

See [architecture and lifecycle diagrams](docs/architecture.md) and the [verification log](docs/verification.md) for actual test results and environment limitations. Latest private [GitHub Actions verification](https://github.com/iamafaqashfaq/orderflow-erp-demo/actions/runs/52018816165) passed all three jobs: **16 backend tests, 7 Flutter tests, Flutter web compilation and HTML preview smoke checks** (tested code commit `ca0885b`).

## Requirements

- [Microsoft .NET SDK 10 LTS](https://dotnet.microsoft.com/en-us/download/dotnet/10.0)
- [Flutter stable SDK](https://docs.flutter.dev/install) with web support; this project's reference version is Flutter 3.50.4 / Dart 3.14.4.
- Chrome/Chromium for Flutter web development. SQLite is managed by the backend package.

## Run locally

From the project root, start the API in one terminal:

```bash
dotnet run --project backend/OrderFlow.Api.csproj --urls http://localhost:5080
```

Use a separate terminal for the Flutter web client:

```bash
cd frontend
flutter pub get
flutter run -d chrome --web-port=8080 --dart-define=API_BASE_URL=http://localhost:5080
```

Navigate to localhost:8080. To host a local web-server build without launching Chrome from the SDK, replace `-d chrome` with `-d web-server` and open that same address manually.

The backend seeds 12 synthetic orders on a new local database. Default database: `backend/data/orderflow.db`; override with `OrderFlow__DatabasePath=/absolute/path/to/orderflow.db`. Database files are ignored by Git. Stop the server before deleting a local demo database to reset its content. For another local frontend origin, configure `OrderFlow__AllowedOrigins__0=http://localhost:PORT`.

## API contract

Base URL: `http://localhost:5080`. JSON keys use camelCase; status values use PascalCase.

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/health` | Service liveness |
| GET | `/api/dashboard` | Total, counts by status and overdue count |
| GET | `/api/orders?status=Confirmed&q=example` | Filter and search; omit either query parameter for all |
| GET | `/api/orders/{id}` | Full order with timeline and allowed transitions |
| POST | `/api/orders/{id}/transitions` | Change status with optimistic concurrency |

An order item includes id, orderNumber, customer, product, quantity, priority, status, dueDate, createdAt, updatedAt, and version. The detail adds a timeline array (fromStatus, toStatus, occurredAt) and allowedTransitions.

Transition body:

```json
{
  "targetStatus": "Confirmed",
  "expectedVersion": 1
}
```

Example local requests:

```bash
curl http://localhost:5080/api/dashboard
curl 'http://localhost:5080/api/orders?status=Draft'
curl http://localhost:5080/api/orders/4
# Adapt the ID, targetStatus and expectedVersion using the latest detail response.
curl -X POST http://localhost:5080/api/orders/4/transitions \
  -H 'Content-Type: application/json' \
  -d '{"targetStatus":"Confirmed","expectedVersion":1}'
```

Malformed/unknown status input returns HTTP 400; nonexistent orders return 404; illegal or stale transitions return 409. Inspect the returned problem details and refresh order detail before retrying.

## Test and build

```bash
dotnet test tests/OrderFlow.Tests.csproj
cd frontend
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build web --dart-define=API_BASE_URL=http://localhost:5080
```

For the standalone Dart HTTP integration smoke test against a freshly seeded disposable API database, see [frontend/README.md](frontend/README.md).

The CI workflow runs API tests, Flutter static analysis (informational migration notices non-fatal), widget tests, a production web build and HTML-preview smoke tests when manually started via Actions → Verify demo → Run workflow. It does not run on push or pull request, deploy, or publish any data. Standard Ubuntu runners and bounded job timeouts cap the run at 35 runner-minutes; confirm included private-repository quota before dispatching.

## Offline visual preview

Open [preview/index.html](preview/index.html) locally for a separate, self-contained HTML mock demonstrating the intended interactions against synthetic in-memory state. **This is not the Flutter application and does not call the API or persist to SQLite.** It is provided solely for reviewing the experience without installing either SDK. A local screenshot is provided at [preview/orderflow-preview.png](preview/orderflow-preview.png). Run `node preview/smoke-test.cjs` from the project root to exercise the HTML preview’s core interaction logic in a lightweight DOM adapter.

## Production considerations

The API is a local demonstration and does not implement authentication or authorization. Do not expose it publicly as a production service. See [architecture notes](docs/architecture.md) for transaction/concurrency, SQL Server portability and deployment considerations.
