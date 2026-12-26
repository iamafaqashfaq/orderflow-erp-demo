using OrderFlow.Api;
using Xunit;
using static OrderFlow.Api.OrderStatus;

namespace OrderFlow.Tests;

public sealed class WorkflowTests
{
    [Theory]
    [InlineData(Draft, Confirmed)]
    [InlineData(Draft, Cancelled)]
    [InlineData(Confirmed, InProduction)]
    [InlineData(Confirmed, Cancelled)]
    [InlineData(InProduction, ReadyToShip)]
    [InlineData(ReadyToShip, Shipped)]
    public void ValidMoves(OrderStatus from, OrderStatus to) =>
        Assert.True(OrderWorkflow.CanTransition(from, to));

    [Fact]
    public void OnlyDocumentedMovesAllowed()
    {
        var expected = new HashSet<(OrderStatus, OrderStatus)>
        {
            (Draft, Confirmed), (Draft, Cancelled), (Confirmed, InProduction),
            (Confirmed, Cancelled), (InProduction, ReadyToShip), (ReadyToShip, Shipped)
        };
        foreach (var from in Enum.GetValues<OrderStatus>())
        foreach (var to in Enum.GetValues<OrderStatus>())
            Assert.Equal(expected.Contains((from,to)), OrderWorkflow.CanTransition(from,to));
    }

    [Theory]
    [InlineData("")]
    [InlineData("2")]
    [InlineData("NotAStatus")]
    public void RejectInvalidNames(string name) => Assert.False(OrderWorkflow.TryParse(name, out _));
}
