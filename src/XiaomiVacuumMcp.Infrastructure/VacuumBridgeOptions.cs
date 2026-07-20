using System.Net;
using Microsoft.Extensions.Options;

namespace XiaomiVacuumMcp.Infrastructure;

public sealed class VacuumBridgeOptions
{
    public const string SectionName = "VacuumBridge";

    public Uri BaseAddress { get; set; } = new("http://127.0.0.1:8765");

    public TimeSpan OperationTimeout { get; set; } = TimeSpan.FromSeconds(15);
}

public sealed class VacuumBridgeOptionsValidator : IValidateOptions<VacuumBridgeOptions>
{
    public ValidateOptionsResult Validate(string? name, VacuumBridgeOptions options)
    {
        if (options.BaseAddress is null || !options.BaseAddress.IsAbsoluteUri)
        {
            return ValidateOptionsResult.Fail("VacuumBridge:BaseAddress must be an absolute URI.");
        }

        if (!string.Equals(options.BaseAddress.Scheme, Uri.UriSchemeHttp, StringComparison.OrdinalIgnoreCase))
        {
            return ValidateOptionsResult.Fail("VacuumBridge:BaseAddress must use http on loopback.");
        }

        if (!IPAddress.TryParse(options.BaseAddress.Host, out var address) || !IPAddress.IsLoopback(address))
        {
            return ValidateOptionsResult.Fail("VacuumBridge:BaseAddress must point to a literal loopback address.");
        }

        if (options.OperationTimeout < TimeSpan.FromSeconds(1) || options.OperationTimeout > TimeSpan.FromMinutes(1))
        {
            return ValidateOptionsResult.Fail("VacuumBridge:OperationTimeout must be between 1 and 60 seconds.");
        }

        return ValidateOptionsResult.Success;
    }
}
