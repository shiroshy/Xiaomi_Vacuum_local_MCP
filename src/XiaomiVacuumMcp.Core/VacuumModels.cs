using System.Text.Json.Serialization;

namespace XiaomiVacuumMcp.Core;

[JsonConverter(typeof(JsonStringEnumConverter<VacuumCommand>))]
public enum VacuumCommand
{
    Start,
    Pause,
    Dock,
    Locate
}

public sealed record VacuumStatus(
    string State,
    int? Battery,
    bool IsCleaning,
    bool IsDocked,
    bool IsReturning,
    string? Error,
    string Adapter,
    string Model,
    string? Mode = null,
    string? ChargingState = null,
    int? MainBrushLifePercent = null,
    int? MainBrushLeftHours = null,
    int? SideBrushLifePercent = null,
    int? SideBrushLeftHours = null,
    int? FilterLifePercent = null,
    int? FilterLeftHours = null,
    int? CleaningTimeMinutes = null,
    int? CleaningArea = null);

public sealed record VacuumOperationResult(
    bool Success,
    string Operation,
    string Message,
    VacuumStatus? Before,
    VacuumStatus? After,
    bool StateChanged,
    bool Skipped = false);

public sealed class VacuumBridgeException(
    string message,
    int? statusCode = null,
    string? errorCode = null,
    Exception? innerException = null) : Exception(message, innerException)
{
    public int? StatusCode { get; } = statusCode;
    public string? ErrorCode { get; } = errorCode;
}
