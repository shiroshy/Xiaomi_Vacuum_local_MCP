using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using ModelContextProtocol.Client;
using XiaomiVacuumMcp.Core;

namespace XiaomiVacuumMcp.Tests;

public sealed class McpIntegrationTests
{
    [Theory]
    [InlineData("/.well-known/oauth-protected-resource/mcp")]
    [InlineData("/.well-known/oauth-protected-resource")]
    public async Task PrivateNoAuthMetadataRoutesReturnNonEmptyJson404(string path)
    {
        await using var factory = new WebApplicationFactory<Program>();
        using var httpClient = factory.CreateClient();

        using var response = await httpClient.GetAsync(path);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(System.Net.HttpStatusCode.NotFound, response.StatusCode);
        Assert.Equal("application/json", response.Content.Headers.ContentType?.MediaType);
        Assert.Contains("oauth_metadata_not_configured", body, StringComparison.Ordinal);
    }

    [Fact]
    public async Task ProductionProfileWithNoConfirmedCapabilitiesAdvertisesNoTools()
    {
        var profilePath = Path.Combine(Path.GetTempPath(), $"xiaomi-vacuum-empty-{Guid.NewGuid():N}.json");
        await File.WriteAllTextAsync(profilePath, "{\"supportedCapabilities\":[]}");
        try
        {
            await using var factory = new WebApplicationFactory<Program>().WithWebHostBuilder(builder =>
            {
                builder.UseEnvironment("Production");
                builder.UseSetting("XIAOMI_VACUUM_PROFILE", profilePath);
                builder.ConfigureServices(services =>
                {
                    services.RemoveAll<IVacuumBridgeClient>();
                    services.AddSingleton<IVacuumBridgeClient>(new FakeVacuumBridgeClient("docked"));
                });
            });
            using var httpClient = factory.CreateClient();
            await using var transport = new HttpClientTransport(new HttpClientTransportOptions
            {
                Endpoint = new Uri("http://localhost/mcp"),
                TransportMode = HttpTransportMode.StreamableHttp
            }, httpClient);
            await using var client = await McpClient.CreateAsync(transport, cancellationToken: CancellationToken.None);

            var error = await Assert.ThrowsAnyAsync<Exception>(async () =>
                await client.ListToolsAsync(cancellationToken: CancellationToken.None));

            Assert.Equal("McpProtocolException", error.GetType().Name);
            Assert.Contains("tools/list", error.Message, StringComparison.Ordinal);
            Assert.Contains("not available", error.Message, StringComparison.OrdinalIgnoreCase);
        }
        finally
        {
            File.Delete(profilePath);
        }
    }

    [Fact]
    public async Task OfficialClientListsOnlyExpectedToolsWithStrictEmptySchemas()
    {
        await using var factory = new WebApplicationFactory<Program>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<IVacuumBridgeClient>();
                services.AddSingleton<IVacuumBridgeClient>(new FakeVacuumBridgeClient("docked"));
            });
        });
        using var httpClient = factory.CreateClient();
        await using var transport = new HttpClientTransport(new HttpClientTransportOptions
        {
            Endpoint = new Uri("http://localhost/mcp"),
            TransportMode = HttpTransportMode.StreamableHttp
        }, httpClient);
        await using var client = await McpClient.CreateAsync(transport, cancellationToken: CancellationToken.None);

        var tools = await client.ListToolsAsync(cancellationToken: CancellationToken.None);

        Assert.Equal(
            ["vacuum_get_status", "vacuum_locate", "vacuum_pause_cleaning", "vacuum_return_to_dock", "vacuum_start_cleaning"],
            tools.Select(tool => tool.Name).Order().ToArray());
        Assert.All(tools, tool =>
        {
            Assert.Equal("object", tool.JsonSchema.GetProperty("type").GetString());
            Assert.Empty(tool.JsonSchema.GetProperty("properties").EnumerateObject());
            Assert.False(tool.JsonSchema.GetProperty("additionalProperties").GetBoolean());
            Assert.False(tool.ProtocolTool.Annotations?.OpenWorldHint);
            Assert.False(tool.ProtocolTool.Annotations?.DestructiveHint);
        });
        var statusTool = tools.Single(tool => tool.Name == "vacuum_get_status");
        Assert.True(statusTool.ProtocolTool.Annotations?.ReadOnlyHint);
        Assert.True(statusTool.ProtocolTool.Annotations?.IdempotentHint);
    }

    [Fact]
    public async Task OfficialClientReceivesStructuredToolResponseFromFakeAdapter()
    {
        await using var factory = new WebApplicationFactory<Program>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.ConfigureServices(services =>
            {
                services.RemoveAll<IVacuumBridgeClient>();
                services.AddSingleton<IVacuumBridgeClient>(new FakeVacuumBridgeClient("docked"));
            });
        });
        using var httpClient = factory.CreateClient();
        await using var transport = new HttpClientTransport(new HttpClientTransportOptions
        {
            Endpoint = new Uri("http://localhost/mcp"),
            TransportMode = HttpTransportMode.StreamableHttp
        }, httpClient);
        await using var client = await McpClient.CreateAsync(transport, cancellationToken: CancellationToken.None);

        var result = await client.CallToolAsync(
            "vacuum_get_status",
            new Dictionary<string, object?>(),
            cancellationToken: CancellationToken.None);

        Assert.False(result.IsError ?? false);
        Assert.NotNull(result.StructuredContent);
        Assert.Equal("docked", result.StructuredContent.Value.GetProperty("state").GetString());
        Assert.True(result.StructuredContent.Value.GetProperty("success").GetBoolean());
    }
}
