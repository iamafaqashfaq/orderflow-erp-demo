namespace OrderFlow.Api;

public enum OrderStatus { Draft, Confirmed, InProduction, ReadyToShip, Shipped, Cancelled }

public static class OrderWorkflow
{
    private static readonly IReadOnlyDictionary<OrderStatus, OrderStatus[]> Moves =
        new Dictionary<OrderStatus, OrderStatus[]>
        {
            [OrderStatus.Draft] = [OrderStatus.Confirmed, OrderStatus.Cancelled],
            [OrderStatus.Confirmed] = [OrderStatus.InProduction, OrderStatus.Cancelled],
            [OrderStatus.InProduction] = [OrderStatus.ReadyToShip],
            [OrderStatus.ReadyToShip] = [OrderStatus.Shipped],
            [OrderStatus.Shipped] = [],
            [OrderStatus.Cancelled] = []
        };

    public static bool TryParse(string? value, out OrderStatus parsed)
    {
        parsed = default;
        if (string.IsNullOrWhiteSpace(value)) return false;
        return Enum.TryParse(value, ignoreCase: true, out parsed)
            && Enum.GetName(parsed)?.Equals(value, StringComparison.OrdinalIgnoreCase) == true;
    }
    public static string[] AllowedTransitions(OrderStatus state) =>
        Moves[state].Select(status => status.ToString()).ToArray();
    public static bool CanTransition(OrderStatus current, OrderStatus target) => Moves[current].Contains(target);
}

public sealed record OrderSummary(
    int Id, string OrderNumber, string Customer, string Product, int Quantity, string Priority,
    string Status, string DueDate, string CreatedAt, string UpdatedAt, int Version);
public sealed record TimelineEntry(string? FromStatus, string ToStatus, string OccurredAt);
public sealed record OrderDetail(
    int Id, string OrderNumber, string Customer, string Product, int Quantity, string Priority,
    string Status, string DueDate, string CreatedAt, string UpdatedAt, int Version,
    IReadOnlyList<TimelineEntry> Timeline, string[] AllowedTransitions)
{
    public static OrderDetail From(OrderSummary order, IReadOnlyList<TimelineEntry> timeline) =>
        new(order.Id, order.OrderNumber, order.Customer, order.Product, order.Quantity, order.Priority,
            order.Status, order.DueDate, order.CreatedAt, order.UpdatedAt, order.Version,
            timeline, OrderWorkflow.AllowedTransitions(Enum.Parse<OrderStatus>(order.Status)));
}
public sealed record Dashboard(int Total, Dictionary<string,int> ByStatus, int Overdue);
public sealed record TransitionRequest(string? TargetStatus, int? ExpectedVersion);
public enum TransitionOutcome { Updated, NotFound, StaleVersion, InvalidTransition }
public sealed record TransitionResult(TransitionOutcome Outcome, OrderDetail? Order = null);
