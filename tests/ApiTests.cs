using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Data.Sqlite;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using OrderFlow.Api;
using Xunit;

namespace OrderFlow.Tests;

public sealed class ApiTests : IDisposable
{
    private readonly string directory = Path.Combine(Path.GetTempPath(), "orderflow-api-" + Guid.NewGuid().ToString("N"));
    private readonly WebApplicationFactory<Program> factory;
    public ApiTests()
    {
        var path = Path.Combine(directory, "test.db");
        factory = new WebApplicationFactory<Program>();
        factory = factory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.RemoveAll<OrderStore>();
            services.AddSingleton(new OrderStore(path, TimeProvider.System));
        }));
    }

    [Fact]
    public async Task ListingDashboardAndDetailHaveExpectedJsonContract()
    {
        using var client = factory.CreateClient();
        using var list = await Json(client, "/api/orders?status=Draft&q=blue");
        var order = Assert.Single(list.RootElement.EnumerateArray());
        Assert.Equal("Draft", order.GetProperty("status").GetString());
        Assert.Equal("Blue Oak Supply", order.GetProperty("customer").GetString());
        using var detail = await Json(client, $"/api/orders/{order.GetProperty("id").GetInt32()}");
        Assert.Contains(detail.RootElement.GetProperty("allowedTransitions").EnumerateArray(),
            status => status.GetString() == "Confirmed");
        Assert.Single(detail.RootElement.GetProperty("timeline").EnumerateArray());
        using var dashboard = await Json(client, "/api/dashboard");
        Assert.Equal(12, dashboard.RootElement.GetProperty("total").GetInt32());
        Assert.Equal(2, dashboard.RootElement.GetProperty("byStatus").GetProperty("Draft").GetInt32());
    }

    [Fact]
    public async Task ValidAndInvalidTransitionsReturnExpectedHttpStatus()
    {
        using var client = factory.CreateClient();
        using var list = await Json(client, "/api/orders?status=Draft");
        var order = list.RootElement.EnumerateArray().First();
        var endpoint = $"/api/orders/{order.GetProperty("id").GetInt32()}/transitions";
        var version = order.GetProperty("version").GetInt32();
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync(endpoint, new { targetStatus = "unknown", expectedVersion = version })).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync(endpoint, new { targetStatus = "Shipped", expectedVersion = version })).StatusCode);
        var valid = await client.PostAsJsonAsync(endpoint, new { targetStatus = "Confirmed", expectedVersion = version });
        Assert.Equal(HttpStatusCode.OK, valid.StatusCode);
        using var changed = JsonDocument.Parse(await valid.Content.ReadAsStringAsync());
        Assert.Equal("Confirmed", changed.RootElement.GetProperty("status").GetString());
        Assert.Equal(version + 1, changed.RootElement.GetProperty("version").GetInt32());
        var stale = await client.PostAsJsonAsync(endpoint, new { targetStatus = "Cancelled", expectedVersion = version });
        Assert.Equal(HttpStatusCode.Conflict, stale.StatusCode);
        Assert.Equal("Order changed", (await stale.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("title").GetString());
        Assert.Equal(HttpStatusCode.NotFound, (await client.PostAsJsonAsync("/api/orders/999/transitions", new { targetStatus = "Confirmed", expectedVersion = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync("/api/orders/999")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.GetAsync("/api/orders?status=bogus")).StatusCode);
    }

    private static async Task<JsonDocument> Json(HttpClient client, string path)
    {
        var response = await client.GetAsync(path);
        response.EnsureSuccessStatusCode();
        return JsonDocument.Parse(await response.Content.ReadAsStringAsync());
    }
    public void Dispose()
    {
        factory.Dispose();
        SqliteConnection.ClearAllPools();
        if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
    }
}
