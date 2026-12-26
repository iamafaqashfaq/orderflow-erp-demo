using Microsoft.Data.Sqlite;
using OrderFlow.Api;
using Xunit;
using static OrderFlow.Api.OrderStatus;

namespace OrderFlow.Tests;

public sealed class OrderStoreTests : IDisposable
{
    private readonly string directory = Path.Combine(Path.GetTempPath(), "orderflow-test-" + Guid.NewGuid().ToString("N"));
    private string DbPath => Path.Combine(directory, "test.db");
    private static readonly TimeProvider Clock = new FixedClock(new DateTimeOffset(2026, 4, 1, 12, 0, 0, TimeSpan.Zero));

    [Fact]
    public void PersistsTransitionAndHistoryAcrossStoreInstances()
    {
        var store = new OrderStore(DbPath, Clock);
        store.Initialize();
        var draft = store.List(Draft, null).First();
        var result = store.Transition(draft.Id, Confirmed, draft.Version);
        Assert.Equal(TransitionOutcome.Updated, result.Outcome);
        Assert.Equal(draft.Version + 1, result.Order!.Version);

        var reopened = new OrderStore(DbPath, Clock);
        reopened.Initialize();
        var saved = reopened.Get(draft.Id)!;
        Assert.Equal(nameof(Confirmed), saved.Status);
        Assert.Equal(new TimelineEntry(nameof(Draft), nameof(Confirmed), Clock.GetUtcNow().ToString("O")), saved.Timeline.Last());
        Assert.Equal(draft.Version + 1, saved.Version);
        Assert.Equal(12, reopened.List(null, null).Count);
    }

    [Fact]
    public void RejectedTransitionAndStaleWriteDoNotAppendHistory()
    {
        var store = new OrderStore(DbPath, Clock);
        store.Initialize();
        var draft = store.List(Draft, null).First();
        Assert.Equal(TransitionOutcome.InvalidTransition, store.Transition(draft.Id, Shipped, draft.Version).Outcome);
        Assert.Equal(TransitionOutcome.Updated, store.Transition(draft.Id, Confirmed, draft.Version).Outcome);
        Assert.Equal(TransitionOutcome.StaleVersion, store.Transition(draft.Id, Cancelled, draft.Version).Outcome);
        var detail = store.Get(draft.Id)!;
        Assert.Equal(2, detail.Timeline.Count);
        Assert.Equal(nameof(Confirmed), detail.Status);
    }

    [Fact]
    public async Task ConcurrentTransitionsOnlyOneSucceeds()
    {
        var store = new OrderStore(DbPath, Clock);
        store.Initialize();
        var draft = store.List(Draft, null).First();
        var results = await Task.WhenAll(
            Task.Run(() => store.Transition(draft.Id, Confirmed, draft.Version)),
            Task.Run(() => store.Transition(draft.Id, Cancelled, draft.Version)));
        Assert.Single(results, result => result.Outcome == TransitionOutcome.Updated);
        Assert.Single(results, result => result.Outcome == TransitionOutcome.StaleVersion);
        Assert.Equal(2, store.Get(draft.Id)!.Timeline.Count);
    }

    [Fact]
    public void DashboardAndLiteralSearchUseActualRows()
    {
        var store = new OrderStore(DbPath, Clock);
        store.Initialize();
        Assert.Equal(12, store.Dashboard().Total);
        Assert.Equal(2, store.Dashboard().Overdue);
        var order = Assert.Single(store.List(InProduction, "northwind"));
        Assert.Equal("OF-1001", order.OrderNumber);
        Assert.Empty(store.List(null, "' OR 1=1 --"));
        Assert.Null(store.Get(-1));
    }

    public void Dispose()
    {
        SqliteConnection.ClearAllPools();
        if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
    }
    private sealed class FixedClock(DateTimeOffset at) : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => at;
    }
}
