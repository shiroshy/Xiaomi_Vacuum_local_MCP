using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using XiaomiVacuumMcp.Core;

namespace XiaomiVacuumMcp.Infrastructure;

public sealed class VacuumBridgeClient(
    HttpClient httpClient,
    IOptions<VacuumBridgeOptions> options,
    ILogger<VacuumBridgeClient> logger) : IVacuumBridgeClient
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly TimeSpan _operationTimeout = options.Value.OperationTimeout;

    public async Task<VacuumStatus> GetStatusAsync(CancellationToken cancellationToken)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(_operationTimeout);

        try
        {
            using var response = await httpClient.GetAsync("status", timeout.Token).ConfigureAwait(false);
            var payload = await ReadOrThrowAsync<BridgeStatusResponse>(response, timeout.Token).ConfigureAwait(false);
            return new VacuumStatus(
                payload.State,
                payload.Battery,
                payload.IsCleaning,
                payload.IsDocked,
                payload.IsReturning,
                payload.Error,
                payload.Adapter,
                payload.Model,
                payload.Mode,
                payload.ChargingState,
                payload.MainBrushLifePercent,
                payload.MainBrushLeftHours,
                payload.SideBrushLifePercent,
                payload.SideBrushLeftHours,
                payload.FilterLifePercent,
                payload.FilterLeftHours,
                payload.CleaningTimeMinutes,
                payload.CleaningArea);
        }
        catch (OperationCanceledException exception) when (!cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning("Vacuum bridge status request timed out after {TimeoutMs} ms", _operationTimeout.TotalMilliseconds);
            throw new VacuumBridgeException("Python bridge status request timed out.", errorCode: "bridge_timeout", innerException: exception);
        }
        catch (HttpRequestException exception)
        {
            throw new VacuumBridgeException("Python bridge is unavailable.", errorCode: "bridge_unavailable", innerException: exception);
        }
    }

    public async Task SendCommandAsync(VacuumCommand command, CancellationToken cancellationToken)
    {
        var path = command switch
        {
            VacuumCommand.Start => "start",
            VacuumCommand.Pause => "pause",
            VacuumCommand.Dock => "dock",
            VacuumCommand.Locate => "locate",
            _ => throw new ArgumentOutOfRangeException(nameof(command), command, "Unknown vacuum command.")
        };

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(_operationTimeout);

        try
        {
            using var response = await httpClient.PostAsJsonAsync(path, new { }, JsonOptions, timeout.Token).ConfigureAwait(false);
            var result = await ReadOrThrowAsync<BridgeOperationResponse>(response, timeout.Token).ConfigureAwait(false);
            if (!result.Success)
            {
                throw new VacuumBridgeException(result.Message, (int)response.StatusCode, "command_rejected");
            }
        }
        catch (OperationCanceledException exception) when (!cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning("Vacuum bridge command {Command} timed out after {TimeoutMs} ms", command, _operationTimeout.TotalMilliseconds);
            throw new VacuumBridgeException("Python bridge command timed out; device state is unknown.", errorCode: "bridge_timeout", innerException: exception);
        }
        catch (HttpRequestException exception)
        {
            throw new VacuumBridgeException("Python bridge is unavailable.", errorCode: "bridge_unavailable", innerException: exception);
        }
    }

    private static async Task<T> ReadOrThrowAsync<T>(HttpResponseMessage response, CancellationToken cancellationToken)
    {
        if (!response.IsSuccessStatusCode)
        {
            BridgeErrorResponse? error = null;
            try
            {
                error = await response.Content.ReadFromJsonAsync<BridgeErrorResponse>(JsonOptions, cancellationToken).ConfigureAwait(false);
            }
            catch (JsonException)
            {
                // A malformed error body must not hide the HTTP status.
            }

            throw new VacuumBridgeException(
                error?.Detail ?? $"Python bridge returned HTTP {(int)response.StatusCode}.",
                (int)response.StatusCode,
                error?.Code ?? "bridge_error");
        }

        return await response.Content.ReadFromJsonAsync<T>(JsonOptions, cancellationToken).ConfigureAwait(false)
            ?? throw new VacuumBridgeException("Python bridge returned an empty response.", (int)response.StatusCode, "empty_response");
    }
}
