using System.Security.Cryptography;
using System.Text;

namespace Sethu.Windows.Core.Protocol;

/// <summary>
/// 8-character pairing verification code shared by all Sethu clients:
/// public keys in SPKI DER, larger first (unsigned), timestamp decimal ASCII,
/// SHA-256, first 4 bytes as uppercase hex.
/// </summary>
public static class PairingVerificationCode
{
    public static string Compute(ReadOnlySpan<byte> publicKeyA, ReadOnlySpan<byte> publicKeyB, long timestamp)
    {
        var sorted = CompareUnsigned(publicKeyA, publicKeyB) < 0
            ? Concat(publicKeyB, publicKeyA)
            : Concat(publicKeyA, publicKeyB);
        var timestampBytes = Encoding.ASCII.GetBytes(timestamp.ToString(System.Globalization.CultureInfo.InvariantCulture));
        var input = new byte[sorted.Length + timestampBytes.Length];
        Buffer.BlockCopy(sorted, 0, input, 0, sorted.Length);
        Buffer.BlockCopy(timestampBytes, 0, input, sorted.Length, timestampBytes.Length);
        var digest = SHA256.HashData(input);
        return Convert.ToHexString(digest.AsSpan(0, 4));
    }

    internal static int CompareUnsigned(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b)
    {
        var common = Math.Min(a.Length, b.Length);
        for (var i = 0; i < common; i++)
        {
            if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
        }
        return a.Length == b.Length ? 0 : (a.Length < b.Length ? -1 : 1);
    }

    private static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b)
    {
        var result = new byte[a.Length + b.Length];
        a.CopyTo(result.AsSpan(0, a.Length));
        b.CopyTo(result.AsSpan(a.Length));
        return result;
    }
}
