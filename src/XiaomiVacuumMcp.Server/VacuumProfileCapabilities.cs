using System.Text.Json;

namespace XiaomiVacuumMcp.Server;

internal static class VacuumProfileCapabilities
{
    private static readonly HashSet<string> Allowed = new(StringComparer.Ordinal)
    {
        "status", "start", "pause", "dock", "locate"
    };

    public static IReadOnlySet<string> Load(string contentRoot, bool fake, string? configuredPath = null)
    {
        if (fake)
        {
            return new HashSet<string>(Allowed, StringComparer.Ordinal);
        }

        var candidates = new[]
        {
            configuredPath,
            Path.Combine(Directory.GetCurrentDirectory(), "config", "vacuum-profile.json"),
            Path.GetFullPath(Path.Combine(contentRoot, "..", "..", "config", "vacuum-profile.json"))
        };
        var path = candidates.FirstOrDefault(candidate =>
            !string.IsNullOrWhiteSpace(candidate) && File.Exists(candidate));
        if (path is null)
        {
            return new HashSet<string>(StringComparer.Ordinal);
        }

        using var document = JsonDocument.Parse(File.ReadAllText(path));
        if (!document.RootElement.TryGetProperty("supportedCapabilities", out var capabilities) ||
            capabilities.ValueKind != JsonValueKind.Array)
        {
            return new HashSet<string>(StringComparer.Ordinal);
        }

        return capabilities.EnumerateArray()
            .Where(value => value.ValueKind == JsonValueKind.String)
            .Select(value => value.GetString())
            .Where(value => value is not null && Allowed.Contains(value))
            .Select(value => value!)
            .ToHashSet(StringComparer.Ordinal);
    }
}
