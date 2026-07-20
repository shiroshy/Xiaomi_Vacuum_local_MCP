using System.ComponentModel;
using ModelContextProtocol.Server;
using XiaomiVacuumMcp.Core;

namespace XiaomiVacuumMcp.Server;

[McpServerToolType]
public sealed class VacuumTools(VacuumControlService control, ILogger<VacuumTools> logger)
{
    [McpServerTool(Name = "vacuum_get_status", UseStructuredContent = true,
        ReadOnly = true, Destructive = false, Idempotent = true, OpenWorld = false)]
    [Description("Получить текущий статус подтверждённого Xiaomi-пылесоса. Read the current status of the confirmed Xiaomi vacuum. No arguments are accepted.")]
    public Task<VacuumToolResponse> GetStatusAsync(CancellationToken cancellationToken) =>
        RunAsync("vacuum_get_status", () => GetStatusCoreAsync(cancellationToken));

    [McpServerTool(Name = "vacuum_start_cleaning", UseStructuredContent = true,
        ReadOnly = false, Destructive = false, Idempotent = true, OpenWorld = false)]
    [Description("Начать общую уборку, только если пылесос ещё не убирает. Start general cleaning only when the vacuum is not already cleaning. No arguments are accepted.")]
    public Task<VacuumToolResponse> StartCleaningAsync(CancellationToken cancellationToken) =>
        RunCommandAsync("vacuum_start_cleaning", VacuumCommand.Start, cancellationToken);

    [McpServerTool(Name = "vacuum_pause_cleaning", UseStructuredContent = true,
        ReadOnly = false, Destructive = false, Idempotent = true, OpenWorld = false)]
    [Description("Остановить текущую уборку, только если пылесос убирает; на dreame.p2140p документированное действие Stop Sweeping переводит его в idle. Stop/pause cleaning only while the vacuum is cleaning; on dreame.p2140p the documented Stop Sweeping action enters idle. No arguments are accepted.")]
    public Task<VacuumToolResponse> PauseCleaningAsync(CancellationToken cancellationToken) =>
        RunCommandAsync("vacuum_pause_cleaning", VacuumCommand.Pause, cancellationToken);

    [McpServerTool(Name = "vacuum_return_to_dock", UseStructuredContent = true,
        ReadOnly = false, Destructive = false, Idempotent = true, OpenWorld = false)]
    [Description("Вернуть пылесос на базу, если он ещё не на базе и не возвращается. Return the vacuum to its dock unless already docked or returning. No arguments are accepted.")]
    public Task<VacuumToolResponse> ReturnToDockAsync(CancellationToken cancellationToken) =>
        RunCommandAsync("vacuum_return_to_dock", VacuumCommand.Dock, cancellationToken);

    [McpServerTool(Name = "vacuum_locate", UseStructuredContent = true,
        ReadOnly = false, Destructive = false, Idempotent = false, OpenWorld = false)]
    [Description("Воспроизвести безопасный звуковой сигнал поиска на пылесосе. Play the vacuum's safe locate sound. No arguments are accepted.")]
    public Task<VacuumToolResponse> LocateAsync(CancellationToken cancellationToken) =>
        RunCommandAsync("vacuum_locate", VacuumCommand.Locate, cancellationToken);

    private async Task<VacuumToolResponse> GetStatusCoreAsync(CancellationToken cancellationToken)
    {
        var status = await control.GetStatusAsync(cancellationToken).ConfigureAwait(false);
        return VacuumToolResponse.FromStatus(status);
    }

    private Task<VacuumToolResponse> RunCommandAsync(string tool, VacuumCommand command, CancellationToken cancellationToken) =>
        RunAsync(tool, async () => VacuumToolResponse.FromOperation(
            await control.ExecuteAsync(command, cancellationToken).ConfigureAwait(false)));

    private async Task<VacuumToolResponse> RunAsync(string tool, Func<Task<VacuumToolResponse>> action)
    {
        var auditId = Guid.NewGuid().ToString("N");
        logger.LogInformation("Vacuum audit started {AuditId} {Tool}", auditId, tool);
        try
        {
            var response = await action().ConfigureAwait(false);
            logger.LogInformation("Vacuum audit completed {AuditId} {Tool} Success={Success} Changed={StateChanged}",
                auditId, tool, response.Success, response.StateChanged);
            return response with { AuditId = auditId };
        }
        catch (VacuumBridgeException exception)
        {
            logger.LogWarning("Vacuum audit failed {AuditId} {Tool} Code={ErrorCode} HttpStatus={HttpStatus}",
                auditId, tool, exception.ErrorCode, exception.StatusCode);
            return new VacuumToolResponse(
                Success: false,
                Message: exception.Message,
                State: null,
                Battery: null,
                StateChanged: false,
                Skipped: false,
                ErrorCode: exception.ErrorCode ?? "bridge_error",
                AuditId: auditId);
        }
    }
}

public sealed record VacuumToolResponse(
    bool Success,
    string Message,
    string? State,
    int? Battery,
    bool StateChanged,
    bool Skipped,
    string? ErrorCode,
    string? AuditId,
    string? Mode = null,
    string? ChargingState = null,
    int? MainBrushLifePercent = null,
    int? MainBrushLeftHours = null,
    int? SideBrushLifePercent = null,
    int? SideBrushLeftHours = null,
    int? FilterLifePercent = null,
    int? FilterLeftHours = null,
    int? CleaningTimeMinutes = null,
    int? CleaningArea = null)
{
    public static VacuumToolResponse FromStatus(VacuumStatus status) => new(
        true,
        "Статус получен по локальной сети / Status read over LAN.",
        status.State,
        status.Battery,
        false,
        false,
        status.Error,
        null,
        status.Mode,
        status.ChargingState,
        status.MainBrushLifePercent,
        status.MainBrushLeftHours,
        status.SideBrushLifePercent,
        status.SideBrushLeftHours,
        status.FilterLifePercent,
        status.FilterLeftHours,
        status.CleaningTimeMinutes,
        status.CleaningArea);

    public static VacuumToolResponse FromOperation(VacuumOperationResult result) => new(
        result.Success,
        result.Message,
        result.After?.State ?? result.Before?.State,
        result.After?.Battery ?? result.Before?.Battery,
        result.StateChanged,
        result.Skipped,
        null,
        null,
        (result.After ?? result.Before)?.Mode,
        (result.After ?? result.Before)?.ChargingState,
        (result.After ?? result.Before)?.MainBrushLifePercent,
        (result.After ?? result.Before)?.MainBrushLeftHours,
        (result.After ?? result.Before)?.SideBrushLifePercent,
        (result.After ?? result.Before)?.SideBrushLeftHours,
        (result.After ?? result.Before)?.FilterLifePercent,
        (result.After ?? result.Before)?.FilterLeftHours,
        (result.After ?? result.Before)?.CleaningTimeMinutes,
        (result.After ?? result.Before)?.CleaningArea);
}
