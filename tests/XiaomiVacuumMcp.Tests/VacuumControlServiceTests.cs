using XiaomiVacuumMcp.Core;

namespace XiaomiVacuumMcp.Tests;

public sealed class VacuumControlServiceTests
{
    [Fact]
    public async Task StartIsSkippedWhenAlreadyCleaning()
    {
        var fake = new FakeVacuumBridgeClient("cleaning");
        var service = new VacuumControlService(fake);

        var result = await service.ExecuteAsync(VacuumCommand.Start, CancellationToken.None);

        Assert.True(result.Skipped);
        Assert.False(result.StateChanged);
        Assert.Empty(fake.Commands);
    }

    [Fact]
    public async Task StartTransformsStatusAndConfirmsChange()
    {
        var fake = new FakeVacuumBridgeClient("docked");
        var service = new VacuumControlService(fake);

        var result = await service.ExecuteAsync(VacuumCommand.Start, CancellationToken.None);

        Assert.True(result.Success);
        Assert.True(result.StateChanged);
        Assert.Equal("cleaning", result.After?.State);
        Assert.Equal([VacuumCommand.Start], fake.Commands);
    }

    [Fact]
    public async Task LocateDoesNotPerformSecondStatusRead()
    {
        var fake = new FakeVacuumBridgeClient("docked");
        var service = new VacuumControlService(fake);

        var result = await service.ExecuteAsync(VacuumCommand.Locate, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Null(result.After);
        Assert.Equal(1, fake.StatusReads);
    }
}

internal sealed class FakeVacuumBridgeClient(string initialState) : IVacuumBridgeClient
{
    private string _state = initialState;
    public List<VacuumCommand> Commands { get; } = [];
    public int StatusReads { get; private set; }

    public Task<VacuumStatus> GetStatusAsync(CancellationToken cancellationToken)
    {
        StatusReads++;
        return Task.FromResult(new VacuumStatus(
            _state,
            80,
            _state == "cleaning",
            _state == "docked",
            _state == "returning",
            null,
            "fake",
            "fake.vacuum.test"));
    }

    public Task SendCommandAsync(VacuumCommand command, CancellationToken cancellationToken)
    {
        Commands.Add(command);
        _state = command switch
        {
            VacuumCommand.Start => "cleaning",
            VacuumCommand.Pause => "paused",
            VacuumCommand.Dock => "returning",
            VacuumCommand.Locate => _state,
            _ => throw new ArgumentOutOfRangeException(nameof(command))
        };
        return Task.CompletedTask;
    }
}
