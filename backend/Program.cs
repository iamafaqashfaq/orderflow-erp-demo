using System.Text.Json;
using OrderFlow.Api;

var builder = WebApplication.CreateBuilder(args);
builder.Services.ConfigureHttpJsonOptions(options =>
{
    options.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
    options.SerializerOptions.DictionaryKeyPolicy = null;
});
builder.Services.AddProblemDetails();
builder.Services.AddSingleton(_ =>
{
    var configured = builder.Configuration["OrderFlow:DatabasePath"];
    var path = Path.GetFullPath(configured ?? Path.Combine(builder.Environment.ContentRootPath, "data", "orderflow.db"));
    return new OrderStore(path, TimeProvider.System);
});
string[] origins = builder.Configuration.GetSection("OrderFlow:AllowedOrigins").Get<string[]>()
    ?? ["http://localhost:8080", "http://localhost:3000", "http://localhost:5173",
        "http://127.0.0.1:8080", "http://127.0.0.1:3000", "http://127.0.0.1:5173"];
builder.Services.AddCors(options =>
    options.AddPolicy("Frontend", policy => policy.WithOrigins(origins).AllowAnyHeader().AllowAnyMethod()));

var app = builder.Build();
app.UseExceptionHandler();
app.UseCors("Frontend");

var store = app.Services.GetRequiredService<OrderStore>();
store.Initialize();

app.MapGet("/api/health", () => Results.Ok(new { status = "ok" }));

app.MapGet("/api/orders", (string? status, string? q, OrderStore repository) =>
{
    OrderStatus? filter = null;
    if (!string.IsNullOrWhiteSpace(status))
    {
        if (!OrderWorkflow.TryParse(status, out var parsed))
            return Results.Problem(statusCode: 400, title: "Invalid order status",
                detail: "Choose a recognized lifecycle status.");
        filter = parsed;
    }
    if (q?.Length > 100)
        return Results.Problem(statusCode: 400, title: "Search too long", detail: "Use at most 100 characters.");
    return Results.Ok(repository.List(filter, q?.Trim()));
});

app.MapGet("/api/orders/{id:int}", (int id, OrderStore repository) =>
{
    var order = repository.Get(id);
    return order is null
        ? Results.Problem(statusCode: 404, title: "Order not found")
        : Results.Ok(order);
});

app.MapGet("/api/dashboard", (OrderStore repository) => Results.Ok(repository.Dashboard()));

app.MapPost("/api/orders/{id:int}/transitions", (int id, TransitionRequest input, OrderStore repository) =>
{
    if (!OrderWorkflow.TryParse(input.TargetStatus, out var target) || input.ExpectedVersion is null or < 1)
        return Results.Problem(statusCode: 400, title: "Invalid transition request",
            detail: "targetStatus must be a recognized status and expectedVersion must be a positive integer.");

    var result = repository.Transition(id, target, input.ExpectedVersion.Value);
    return result.Outcome switch
    {
        TransitionOutcome.Updated => Results.Ok(result.Order),
        TransitionOutcome.NotFound => Results.Problem(statusCode: 404, title: "Order not found"),
        TransitionOutcome.StaleVersion => Results.Problem(statusCode: 409, title: "Order changed",
            detail: "This order was updated after you loaded it. Refresh its details before retrying."),
        TransitionOutcome.InvalidTransition => Results.Problem(statusCode: 409, title: "Transition not permitted",
            detail: "The target status is not an allowed transition for the order's current state."),
        _ => throw new InvalidOperationException("Unknown transition outcome.")
    };
});

app.Run();

public partial class Program { }
