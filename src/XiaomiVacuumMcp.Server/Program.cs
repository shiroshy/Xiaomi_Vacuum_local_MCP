using Microsoft.Extensions.Options;
using ModelContextProtocol.Server;
using XiaomiVacuumMcp.Core;
using XiaomiVacuumMcp.Infrastructure;
using XiaomiVacuumMcp.Server;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:5050");
var enabledCapabilities = VacuumProfileCapabilities.Load(
    builder.Environment.ContentRootPath,
    builder.Environment.IsEnvironment("Testing") || Environment.GetEnvironmentVariable("XIAOMI_VACUUM_FAKE") == "1",
    builder.Configuration["XIAOMI_VACUUM_PROFILE"]);

builder.Services.AddSingleton<IValidateOptions<VacuumBridgeOptions>, VacuumBridgeOptionsValidator>();
builder.Services.AddOptions<VacuumBridgeOptions>()
    .Bind(builder.Configuration.GetSection(VacuumBridgeOptions.SectionName))
    .ValidateOnStart();

builder.Services.AddHttpClient<IVacuumBridgeClient, VacuumBridgeClient>((services, client) =>
{
    var options = services.GetRequiredService<IOptions<VacuumBridgeOptions>>().Value;
    client.BaseAddress = options.BaseAddress;
    client.Timeout = Timeout.InfiniteTimeSpan;
});
builder.Services.AddHttpClient("BridgeHealth", (services, client) =>
{
    var options = services.GetRequiredService<IOptions<VacuumBridgeOptions>>().Value;
    client.BaseAddress = options.BaseAddress;
    client.Timeout = Timeout.InfiniteTimeSpan;
});
builder.Services.AddSingleton<VacuumControlService>();

var inspectorOrigins = builder.Configuration.GetSection("Mcp:AllowedOrigins").Get<string[]>() ?? [];
builder.Services.AddCors(options => options.AddPolicy("McpLoopbackClients", policy =>
{
    if (inspectorOrigins.Length > 0)
    {
        policy.WithOrigins(inspectorOrigins)
            .WithMethods("GET", "POST", "DELETE")
            .WithHeaders("Content-Type", "MCP-Protocol-Version", "Mcp-Session-Id")
            .WithExposedHeaders("Mcp-Session-Id");
    }
}));

builder.Services.AddMcpServer()
    .WithHttpTransport(options => options.Stateless = true)
    .WithStrictTools<VacuumTools>(enabledCapabilities);

var app = builder.Build();
app.UseCors();
app.MapGet("/healthz", async (IHttpClientFactory clients, CancellationToken cancellationToken) =>
{
    try
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(3));
        using var response = await clients.CreateClient("BridgeHealth").GetAsync("health", timeout.Token);
        var payload = await response.Content.ReadFromJsonAsync<BridgeHealth>(cancellationToken: timeout.Token);
        if (response.IsSuccessStatusCode && payload is { Status: "ok", Configured: true })
        {
            return Results.Ok(new { status = "ok", bridge = "ready" });
        }
    }
    catch (Exception error) when (error is HttpRequestException or OperationCanceledException)
    {
        // Health endpoints expose readiness only; transport details stay in structured logs.
        app.Logger.LogWarning("Bridge health check failed: {ErrorType}", error.GetType().Name);
    }

    return Results.Json(new { status = "degraded", bridge = "not_ready" }, statusCode: 503);
});
// This private MCP target intentionally has no upstream OAuth server. A JSON
// 404 lets tunnel-client v0.0.10 exhaust both RFC 9728 candidates and classify
// discovery as optional; its empty-body 404 path otherwise remains degraded.
static IResult NoOAuthMetadata() => Results.Json(
    new { error = "oauth_metadata_not_configured" },
    statusCode: StatusCodes.Status404NotFound);
app.MapGet("/.well-known/oauth-protected-resource/mcp", NoOAuthMetadata);
app.MapGet("/.well-known/oauth-protected-resource", NoOAuthMetadata);
app.MapMcp("/mcp").RequireCors("McpLoopbackClients");

await app.RunAsync();

public partial class Program;

internal sealed record BridgeHealth(string Status, bool Configured);
