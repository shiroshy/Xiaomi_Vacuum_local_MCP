namespace XiaomiVacuumMcp.Core;

public interface IVacuumBridgeClient
{
    Task<VacuumStatus> GetStatusAsync(CancellationToken cancellationToken);

    Task SendCommandAsync(VacuumCommand command, CancellationToken cancellationToken);
}
