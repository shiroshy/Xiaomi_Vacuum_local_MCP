using System.Reflection;
using Microsoft.Extensions.AI;
using ModelContextProtocol.Server;

namespace XiaomiVacuumMcp.Server;

internal static class StrictMcpToolRegistration
{
    public static IMcpServerBuilder WithStrictTools<TTool>(
        this IMcpServerBuilder builder,
        IReadOnlySet<string> enabledCapabilities)
        where TTool : class
    {
        foreach (var method in typeof(TTool).GetMethods(
                     BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.Instance))
        {
            var attribute = method.GetCustomAttribute<McpServerToolAttribute>();
            if (attribute is null || attribute.Name is null || !IsEnabled(attribute.Name, enabledCapabilities))
            {
                continue;
            }

            builder.Services.AddSingleton(serviceProvider => McpServerTool.Create(
                method,
                request => ActivatorUtilities.CreateInstance<TTool>(
                    request.Services ?? throw new InvalidOperationException("MCP request services are unavailable.")),
                new McpServerToolCreateOptions
                {
                    Services = serviceProvider,
                    SchemaCreateOptions = new AIJsonSchemaCreateOptions
                    {
                        TransformOptions = new AIJsonSchemaTransformOptions
                        {
                            DisallowAdditionalProperties = true
                        }
                    }
                }));
        }

        return builder;
    }

    private static bool IsEnabled(string toolName, IReadOnlySet<string> enabledCapabilities)
    {
        var capability = toolName switch
        {
            "vacuum_get_status" => "status",
            "vacuum_start_cleaning" => "start",
            "vacuum_pause_cleaning" => "pause",
            "vacuum_return_to_dock" => "dock",
            "vacuum_locate" => "locate",
            _ => null
        };

        return capability is not null && enabledCapabilities.Contains(capability);
    }
}
