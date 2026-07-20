namespace XiaomiVacuumMcp.Core;

public sealed class VacuumControlService(IVacuumBridgeClient bridgeClient)
{
    public Task<VacuumStatus> GetStatusAsync(CancellationToken cancellationToken) =>
        bridgeClient.GetStatusAsync(cancellationToken);

    public async Task<VacuumOperationResult> ExecuteAsync(
        VacuumCommand command,
        CancellationToken cancellationToken)
    {
        var before = await bridgeClient.GetStatusAsync(cancellationToken).ConfigureAwait(false);
        var skipReason = GetSkipReason(command, before);
        if (skipReason is not null)
        {
            return new VacuumOperationResult(
                Success: true,
                Operation: command.ToString().ToLowerInvariant(),
                Message: skipReason,
                Before: before,
                After: before,
                StateChanged: false,
                Skipped: true);
        }

        await bridgeClient.SendCommandAsync(command, cancellationToken).ConfigureAwait(false);

        VacuumStatus? after = null;
        if (command != VacuumCommand.Locate)
        {
            after = await bridgeClient.GetStatusAsync(cancellationToken).ConfigureAwait(false);
        }

        return new VacuumOperationResult(
            Success: true,
            Operation: command.ToString().ToLowerInvariant(),
            Message: command == VacuumCommand.Locate
                ? "Команда locate принята устройством / Locate command accepted by the device."
                : "Команда выполнена и статус повторно прочитан / Command completed and status was read again.",
            Before: before,
            After: after,
            StateChanged: after is not null && !string.Equals(before.State, after.State, StringComparison.OrdinalIgnoreCase));
    }

    private static string? GetSkipReason(VacuumCommand command, VacuumStatus status) => command switch
    {
        VacuumCommand.Start when status.IsCleaning =>
            "Пылесос уже выполняет уборку / Vacuum is already cleaning.",
        VacuumCommand.Pause when !status.IsCleaning =>
            "Пылесос сейчас не убирает; пауза не отправлена / Vacuum is not cleaning; pause was not sent.",
        VacuumCommand.Dock when status.IsDocked || status.IsReturning =>
            "Пылесос уже на базе или возвращается / Vacuum is already docked or returning.",
        _ => null
    };
}
