using System.Net;
using System.Text;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using XiaomiVacuumMcp.Core;
using XiaomiVacuumMcp.Infrastructure;

namespace XiaomiVacuumMcp.Tests;

public sealed class VacuumBridgeClientTests
{
    [Fact]
    public async Task MapsPythonBridgeError()
    {
        using var httpClient = new HttpClient(new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.BadGateway)
        {
            Content = new StringContent("{\"code\":\"device_error\",\"detail\":\"LAN request failed\"}", Encoding.UTF8, "application/json")
        })) { BaseAddress = new Uri("http://127.0.0.1:8765/") };
        var client = CreateClient(httpClient, TimeSpan.FromSeconds(1));

        var error = await Assert.ThrowsAsync<VacuumBridgeException>(
            () => client.GetStatusAsync(CancellationToken.None));

        Assert.Equal("device_error", error.ErrorCode);
        Assert.Equal(502, error.StatusCode);
        Assert.Equal("LAN request failed", error.Message);
    }

    [Fact]
    public async Task ConvertsTimeoutToStableErrorCode()
    {
        using var httpClient = new HttpClient(new StubHandler(async (_, cancellationToken) =>
        {
            await Task.Delay(TimeSpan.FromSeconds(5), cancellationToken);
            return new HttpResponseMessage(HttpStatusCode.OK);
        })) { BaseAddress = new Uri("http://127.0.0.1:8765/") };
        var client = CreateClient(httpClient, TimeSpan.FromMilliseconds(30));

        var error = await Assert.ThrowsAsync<VacuumBridgeException>(
            () => client.GetStatusAsync(CancellationToken.None));

        Assert.Equal("bridge_timeout", error.ErrorCode);
    }

    [Fact]
    public async Task RejectsUnknownCommandBeforeSendingHttp()
    {
        var sent = false;
        using var httpClient = new HttpClient(new StubHandler(_ =>
        {
            sent = true;
            return new HttpResponseMessage(HttpStatusCode.OK);
        })) { BaseAddress = new Uri("http://127.0.0.1:8765/") };
        var client = CreateClient(httpClient, TimeSpan.FromSeconds(1));

        await Assert.ThrowsAsync<ArgumentOutOfRangeException>(
            () => client.SendCommandAsync((VacuumCommand)999, CancellationToken.None));
        Assert.False(sent);
    }

    private static VacuumBridgeClient CreateClient(HttpClient httpClient, TimeSpan timeout) => new(
        httpClient,
        Options.Create(new VacuumBridgeOptions { OperationTimeout = timeout }),
        NullLogger<VacuumBridgeClient>.Instance);
}

internal sealed class StubHandler : HttpMessageHandler
{
    private readonly Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> _handler;

    public StubHandler(Func<HttpRequestMessage, HttpResponseMessage> handler) :
        this((request, _) => Task.FromResult(handler(request)))
    {
    }

    public StubHandler(Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> handler) =>
        _handler = handler;

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
        _handler(request, cancellationToken);
}
