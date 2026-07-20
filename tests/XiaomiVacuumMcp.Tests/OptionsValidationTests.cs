using XiaomiVacuumMcp.Infrastructure;

namespace XiaomiVacuumMcp.Tests;

public sealed class OptionsValidationTests
{
    private readonly VacuumBridgeOptionsValidator _validator = new();

    [Fact]
    public void AcceptsLiteralLoopbackHttpAddress()
    {
        var result = _validator.Validate(null, new VacuumBridgeOptions
        {
            BaseAddress = new Uri("http://127.0.0.1:8765/"),
            OperationTimeout = TimeSpan.FromSeconds(15)
        });

        Assert.True(result.Succeeded);
    }

    [Theory]
    [InlineData("http://192.168.1.100:8765/")]
    [InlineData("https://127.0.0.1:8765/")]
    [InlineData("http://example.test:8765/")]
    public void RejectsNonLoopbackOrNonHttpAddress(string address)
    {
        var result = _validator.Validate(null, new VacuumBridgeOptions { BaseAddress = new Uri(address) });

        Assert.True(result.Failed);
    }
}
