namespace XiaomiVacuumMcp.Core;

public static class SecretMasker
{
    public static string MaskToken(string? token)
    {
        if (string.IsNullOrEmpty(token))
        {
            return "<empty>";
        }

        if (token.Length <= 8)
        {
            return new string('*', token.Length);
        }

        return string.Concat(token.AsSpan(0, 4), new string('*', token.Length - 8), token.AsSpan(token.Length - 4));
    }
}
