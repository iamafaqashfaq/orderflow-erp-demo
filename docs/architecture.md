# Architecture

OrderFlow is an independent demonstration of a manufacturing-order read model and controlled lifecycle. It uses synthetic customer/product records and does not replicate any private ERP implementation.

```mermaid
flowchart LR
   U["Operations user"] --> F["Flutter web • dashboard & details"]
   F -->|"JSON over HTTP"| A["ASP.NET Core minimal API"]
   A --> V["Validation + lifecycle rules"]
   V --> R["Relational persistence"]
   R --> S[("SQLite: orders + timeline")]
   A -->|"400 / 404 / 409 problem details"| F
```

## State transitions

```mermaid
stateDiagram-v2
    [*] --> Draft
    Draft --> Confirmed
    Draft --> Cancelled
    Confirmed --> InProduction
    Confirmed --> Cancelled
    InProduction --> ReadyToShip
    ReadyToShip --> Shipped
    Shipped --> [*]
    Cancelled --> [*]
```

The API is the authority for the state machine, not the UI. It checks the requested transition and expected version, persists an event with the new order state, and returns the current detail. Clients use the returned version for the next action. A stale write is rejected instead of silently overwriting an update.

## Persistence

SQLite is used to make a local demonstration accessible. Each order has a primary key, a business order number, product/customer fields, quantity, priority, due date, status, timestamps and version. Timeline rows belong to the order via a foreign key; the latest transition and current order status should agree. The repository boundary keeps data access separated from lifecycle rules.

For a future SQL Server adaptation, choose the SQL Server provider, use database migrations appropriate to that engine, review date/time and identity mapping, and preserve atomic transition + timeline writes. SQL Server rowversion or an integer concurrency token are viable approaches. Validate unique business order numbers, the foreign key, transaction isolation, and conflict responses against a real SQL Server test database before deployment. SQL Server is not implemented or tested in this demo.

## Scope and boundaries

Local-only demonstration with no authentication, production secrets, live ERP integration, or deployment. Before production use, add identity and authorization, audit actor identity, tenant isolation if applicable, database migrations, structured monitoring, retry policy, and appropriate security testing. The timeline demonstrates lifecycle history, not a compliance audit log.
