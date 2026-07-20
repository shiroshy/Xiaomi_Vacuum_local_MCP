using System.Text.Json.Serialization;

namespace XiaomiVacuumMcp.Infrastructure;

internal sealed record BridgeStatusResponse(
    string State,
    int? Battery,
    [property: JsonPropertyName("is_cleaning")] bool IsCleaning,
    [property: JsonPropertyName("is_docked")] bool IsDocked,
    [property: JsonPropertyName("is_returning")] bool IsReturning,
    string? Error,
    string Adapter,
    string Model,
    string? Mode,
    [property: JsonPropertyName("charging_state")] string? ChargingState,
    [property: JsonPropertyName("main_brush_life_percent")] int? MainBrushLifePercent,
    [property: JsonPropertyName("main_brush_left_hours")] int? MainBrushLeftHours,
    [property: JsonPropertyName("side_brush_life_percent")] int? SideBrushLifePercent,
    [property: JsonPropertyName("side_brush_left_hours")] int? SideBrushLeftHours,
    [property: JsonPropertyName("filter_life_percent")] int? FilterLifePercent,
    [property: JsonPropertyName("filter_left_hours")] int? FilterLeftHours,
    [property: JsonPropertyName("cleaning_time_minutes")] int? CleaningTimeMinutes,
    [property: JsonPropertyName("cleaning_area")] int? CleaningArea);

internal sealed record BridgeOperationResponse(bool Success, string Operation, string Message);

internal sealed record BridgeErrorResponse(string? Code, string? Detail);
