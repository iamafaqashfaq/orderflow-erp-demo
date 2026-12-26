using System.Globalization;
using Microsoft.Data.Sqlite;

namespace OrderFlow.Api;

/// <summary>Relational persistence with explicit, atomic optimistic-concurrency checks.</summary>
public sealed class OrderStore(string databasePath, TimeProvider clock)
{
    private const string Columns = "Id, OrderNumber, Customer, Product, Quantity, Priority, Status, DueDate, CreatedAt, UpdatedAt, Version";
    private string ConnectionString => new SqliteConnectionStringBuilder
    {
        DataSource = databasePath,
        ForeignKeys = true,
        DefaultTimeout = 10,
    }.ToString();

    private SqliteConnection Open()
    {
        var db = new SqliteConnection(ConnectionString);
        db.Open();
        return db;
    }
    private static SqliteCommand Command(SqliteConnection db, string sql, SqliteTransaction? tx = null)
    {
        var cmd = db.CreateCommand();
        cmd.Transaction = tx;
        cmd.CommandText = sql;
        return cmd;
    }
    private static string Iso(DateTimeOffset value) => value.ToString("O", CultureInfo.InvariantCulture);
    private static string Day(DateTimeOffset value) => value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    public void Initialize()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(databasePath) ?? ".");
        using var db = Open();
        using (var configure = Command(db, "PRAGMA journal_mode=WAL;")) configure.ExecuteScalar();
        using var tx = db.BeginTransaction();
        using (var schema = Command(db, """
            CREATE TABLE IF NOT EXISTS Orders (
                Id INTEGER PRIMARY KEY,
                OrderNumber TEXT NOT NULL UNIQUE,
                Customer TEXT NOT NULL,
                Product TEXT NOT NULL,
                Quantity INTEGER NOT NULL CHECK (Quantity > 0),
                Priority TEXT NOT NULL CHECK (Priority IN ('Low', 'Normal', 'High')),
                Status TEXT NOT NULL CHECK (Status IN ('Draft','Confirmed','InProduction','ReadyToShip','Shipped','Cancelled')),
                DueDate TEXT NOT NULL,
                CreatedAt TEXT NOT NULL,
                UpdatedAt TEXT NOT NULL,
                Version INTEGER NOT NULL CHECK (Version >= 1)
            );
            CREATE INDEX IF NOT EXISTS IX_Orders_Status_DueDate ON Orders(Status, DueDate);
            CREATE TABLE IF NOT EXISTS OrderTimeline (
                Id INTEGER PRIMARY KEY,
                OrderId INTEGER NOT NULL REFERENCES Orders(Id) ON DELETE CASCADE,
                FromStatus TEXT,
                ToStatus TEXT NOT NULL,
                OccurredAt TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS IX_Timeline_OrderId ON OrderTimeline(OrderId, Id);
            """, tx)) schema.ExecuteNonQuery();

        using var count = Command(db, "SELECT COUNT(*) FROM Orders", tx);
        if (Convert.ToInt64(count.ExecuteScalar()) == 0) Seed(db, tx);
        tx.Commit();
    }

    public IReadOnlyList<OrderSummary> List(OrderStatus? status, string? query)
    {
        using var db = Open();
        using var cmd = Command(db, $"""
            SELECT {Columns} FROM Orders
            WHERE ($status IS NULL OR Status = $status)
              AND ($q IS NULL OR instr(lower(OrderNumber), lower($q)) > 0
                              OR instr(lower(Customer), lower($q)) > 0
                              OR instr(lower(Product), lower($q)) > 0)
            ORDER BY DueDate, Id;
            """);
        cmd.Parameters.AddWithValue("$status", status is null ? DBNull.Value : status.ToString());
        cmd.Parameters.AddWithValue("$q", string.IsNullOrWhiteSpace(query) ? DBNull.Value : query);
        using var reader = cmd.ExecuteReader();
        var result = new List<OrderSummary>();
        while (reader.Read()) result.Add(ReadOrder(reader));
        return result;
    }

    private static OrderSummary ReadOrder(SqliteDataReader r) =>
        new(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetInt32(4), r.GetString(5),
            r.GetString(6), r.GetString(7), r.GetString(8), r.GetString(9), r.GetInt32(10));

    private static OrderSummary? Find(SqliteConnection db, SqliteTransaction tx, int id)
    {
        using var cmd = Command(db, $"SELECT {Columns} FROM Orders WHERE Id = $id", tx);
        cmd.Parameters.AddWithValue("$id", id);
        using var reader = cmd.ExecuteReader();
        return reader.Read() ? ReadOrder(reader) : null;
    }

    private static OrderDetail GetDetail(SqliteConnection db, SqliteTransaction tx, OrderSummary order)
    {
        using var cmd = Command(db, """
            SELECT FromStatus, ToStatus, OccurredAt FROM OrderTimeline
            WHERE OrderId = $id ORDER BY Id
            """, tx);
        cmd.Parameters.AddWithValue("$id", order.Id);
        using var r = cmd.ExecuteReader();
        var history = new List<TimelineEntry>();
        while (r.Read()) history.Add(new(r.IsDBNull(0) ? null : r.GetString(0), r.GetString(1), r.GetString(2)));
        return OrderDetail.From(order, history);
    }

    public OrderDetail? Get(int id)
    {
        using var db = Open();
        using var tx = db.BeginTransaction(deferred: true);
        var order = Find(db, tx, id);
        var detail = order is null ? null : GetDetail(db, tx, order);
        tx.Commit();
        return detail;
    }

    public Dashboard Dashboard()
    {
        using var db = Open();
        using var tx = db.BeginTransaction(deferred: true);
        var counts = Enum.GetNames<OrderStatus>().ToDictionary(status => status, _ => 0);
        using (var cmd = Command(db, "SELECT Status, COUNT(*) FROM Orders GROUP BY Status", tx))
        using (var reader = cmd.ExecuteReader())
            while (reader.Read()) counts[reader.GetString(0)] = reader.GetInt32(1);
        using var overdue = Command(db, """
            SELECT COUNT(*) FROM Orders
            WHERE DueDate < $today AND Status NOT IN ('Shipped', 'Cancelled')
            """, tx);
        overdue.Parameters.AddWithValue("$today", Day(clock.GetUtcNow()));
        var result = new Dashboard(counts.Values.Sum(), counts, Convert.ToInt32(overdue.ExecuteScalar()));
        tx.Commit();
        return result;
    }

    public TransitionResult Transition(int id, OrderStatus target, int expectedVersion)
    {
        using var db = Open();
        // An immediate transaction serializes concurrent writers; the version predicate
        // additionally prevents stale clients from silently overwriting a newer state.
        using var tx = db.BeginTransaction();
        var current = Find(db, tx, id);
        if (current is null) return new(TransitionOutcome.NotFound);
        if (current.Version != expectedVersion) return new(TransitionOutcome.StaleVersion);
        if (!OrderWorkflow.CanTransition(Enum.Parse<OrderStatus>(current.Status), target))
            return new(TransitionOutcome.InvalidTransition);

        var changedAt = Iso(clock.GetUtcNow());
        using var update = Command(db, """
            UPDATE Orders SET Status = $target, UpdatedAt = $now, Version = Version + 1
            WHERE Id = $id AND Version = $version
            """, tx);
        update.Parameters.AddWithValue("$target", target.ToString());
        update.Parameters.AddWithValue("$now", changedAt);
        update.Parameters.AddWithValue("$id", id);
        update.Parameters.AddWithValue("$version", expectedVersion);
        if (update.ExecuteNonQuery() != 1) return new(TransitionOutcome.StaleVersion);
        AppendTimeline(db, tx, id, current.Status, target.ToString(), changedAt);
        var detail = GetDetail(db, tx, current with
        {
            Status = target.ToString(), Version = current.Version + 1, UpdatedAt = changedAt
        });
        tx.Commit();
        return new(TransitionOutcome.Updated, detail);
    }

    private static void AppendTimeline(SqliteConnection db, SqliteTransaction tx, int id,
        string? previous, string next, string at)
    {
        using var cmd = Command(db, """
            INSERT INTO OrderTimeline (OrderId, FromStatus, ToStatus, OccurredAt)
            VALUES ($id, $previous, $next, $now);
            """, tx);
        cmd.Parameters.AddWithValue("$id", id);
        cmd.Parameters.AddWithValue("$previous", previous is null ? DBNull.Value : previous);
        cmd.Parameters.AddWithValue("$next", next);
        cmd.Parameters.AddWithValue("$now", at);
        cmd.ExecuteNonQuery();
    }

    private void Seed(SqliteConnection db, SqliteTransaction tx)
    {
        // Fictional customers, products, orders and quantities; no production data.
        var examples = new (string Customer, string Product, int Qty, string Priority, OrderStatus Status, int DueOffset)[]
        {
            ("Northwind Fabrication", "Mounting bracket kit", 240, "High", OrderStatus.InProduction, -2),
            ("Harborline Works", "Anodized enclosure", 120, "Normal", OrderStatus.Confirmed, 3),
            ("Pinecrest Motion", "Drive coupling set", 85, "High", OrderStatus.ReadyToShip, 1),
            ("Blue Oak Supply", "Control panel frame", 45, "Low", OrderStatus.Draft, 11),
            ("Maple Peak Systems", "Bearing housing", 180, "Normal", OrderStatus.Shipped, -3),
            ("Cobalt Ridge Engineering", "Conveyor guide assembly", 320, "High", OrderStatus.InProduction, 4),
            ("Juniper Industrial", "Sensor mounting plate", 80, "Low", OrderStatus.Cancelled, 6),
            ("Stonebridge Components", "Threaded insert pack", 500, "Normal", OrderStatus.Draft, 8),
            ("Clearwater Robotics", "Servo bracket", 64, "High", OrderStatus.Confirmed, -1),
            ("Lakeside Assembly", "Modular tray", 100, "Normal", OrderStatus.ReadyToShip, 2),
            ("Frostline Industries", "Access cover plate", 200, "Low", OrderStatus.Shipped, -7),
            ("Willowline Materials", "Fastener assortment", 600, "Normal", OrderStatus.InProduction, 5),
        };
        var now = clock.GetUtcNow();
        for (var i = 0; i < examples.Length; i++)
        {
            var row = examples[i];
            var id = i + 1;
            var lifecycle = row.Status == OrderStatus.Cancelled
                ? new[] { OrderStatus.Draft, OrderStatus.Confirmed, OrderStatus.Cancelled }
                : Enum.GetValues<OrderStatus>().Take((int)row.Status + 1).ToArray();
            var created = now.AddDays(-10 - i % 4);
            var latest = created.AddHours(18 * (lifecycle.Length - 1));
            using (var cmd = Command(db, """
                INSERT INTO Orders (Id, OrderNumber, Customer, Product, Quantity, Priority, Status, DueDate, CreatedAt, UpdatedAt, Version)
                VALUES ($id, $number, $customer, $product, $qty, $priority, $status, $due, $created, $updated, $version)
                """, tx))
            {
                cmd.Parameters.AddWithValue("$id", id);
                cmd.Parameters.AddWithValue("$number", $"OF-{1001+i}");
                cmd.Parameters.AddWithValue("$customer", row.Customer);
                cmd.Parameters.AddWithValue("$product", row.Product);
                cmd.Parameters.AddWithValue("$qty", row.Qty);
                cmd.Parameters.AddWithValue("$priority", row.Priority);
                cmd.Parameters.AddWithValue("$status", row.Status.ToString());
                cmd.Parameters.AddWithValue("$due", Day(now.AddDays(row.DueOffset)));
                cmd.Parameters.AddWithValue("$created", Iso(created));
                cmd.Parameters.AddWithValue("$updated", Iso(latest));
                cmd.Parameters.AddWithValue("$version", lifecycle.Length);
                cmd.ExecuteNonQuery();
            }
            for (var k = 0; k < lifecycle.Length; k++)
                AppendTimeline(db, tx, id, k == 0 ? null : lifecycle[k-1].ToString(),
                    lifecycle[k].ToString(), Iso(created.AddHours(18*k)));
        }
    }
}
