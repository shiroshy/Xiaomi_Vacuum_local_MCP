using XiaomiVacuumMcp.Core;

namespace XiaomiVacuumMcp.Tests;

public sealed class SecretMaskerTests
{
    [Fact]
    public void MasksLongTokenKeepingOnlyFourCharactersAtEachEnd()
    {
        var testToken = string.Concat("abcd0123456789abcdef", "012345671184");
        var masked = SecretMasker.MaskToken(testToken);

        Assert.Equal("abcd************************1184", masked);
    }

    [Theory]
    [InlineData(null, "<empty>")]
    [InlineData("", "<empty>")]
    [InlineData("12345678", "********")]
    public void HandlesEmptyAndShortValues(string? value, string expected) =>
        Assert.Equal(expected, SecretMasker.MaskToken(value));
}
