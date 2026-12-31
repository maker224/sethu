using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Sethu.Windows.Core.Protocol;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public sealed class Phase2ContinuityTests
{
    [Fact]
    public void ScannerRequestValidationAndStateTransitions()
    {
        Assert.NotNull(ScanRequest.TryCreate("scan-123"));
        Assert.NotNull(ScanRequest.TryCreate("scan_1", "png", false));
        Assert.Null(ScanRequest.TryCreate(""));
        Assert.Null(ScanRequest.TryCreate("../evil"));
        Assert.Null(ScanRequest.TryCreate("has space"));
        Assert.Null(ScanRequest.TryCreate(new string('a', 81)));
        Assert.Null(ScanRequest.TryCreate("scan-1", "exe"));
        Assert.Null(ScanRequest.TryParse(new JsonObject()));
        Assert.Null(ScanRequest.TryParse(new JsonObject { ["scanId"] = "scan-1", ["targetFormat"] = "docx" }));
        var parsed = ScanRequest.TryParse(new JsonObject
        {
            ["scanId"] = "scan-9", ["targetFormat"] = "PDF", ["enableOcr"] = false
        });
        Assert.Equal("pdf", parsed!.TargetFormat);
        Assert.False(parsed.EnableOcr);
        Assert.Null(ScanStatus.TryParse(new JsonObject { ["scanId"] = "scan-9", ["status"] = "bogus" }));
        Assert.Null(ScanStatus.TryParse(new JsonObject { ["scanId"] = "bad id", ["status"] = "scanning" }));

        var progress = ScanProgress.TryCreate("scan-1")!;
        Assert.Equal(ScanProgress.ScanPhase.Requested, progress.Phase);
        progress.Transition(ScanProgress.ScanPhase.Processing);
        Assert.Equal(ScanProgress.ScanPhase.Requested, progress.Phase);
        progress.Transition(ScanProgress.ScanPhase.Scanning);
        Assert.Equal(ScanProgress.ScanPhase.Scanning, progress.Phase);
        progress.Transition(ScanProgress.ScanPhase.Processing);
        Assert.Equal(ScanProgress.ScanPhase.Processing, progress.Phase);
        progress.Transition(ScanProgress.ScanPhase.Completed);
        Assert.Equal(ScanProgress.ScanPhase.Completed, progress.Phase);
        Assert.True(progress.IsTerminal);
        progress.Transition(ScanProgress.ScanPhase.Scanning);
        Assert.Equal(ScanProgress.ScanPhase.Completed, progress.Phase);

        var cancelled = ScanProgress.TryCreate("scan-2")!;
        cancelled.Transition(ScanProgress.ScanPhase.Scanning);
        Assert.True(cancelled.Apply(new ScanStatus("scan-2", "cancelled", null)));
        Assert.Equal(ScanProgress.ScanPhase.Cancelled, cancelled.Phase);
        Assert.True(cancelled.IsTerminal);

        var failed = ScanProgress.TryCreate("scan-3")!;
        failed.Transition(ScanProgress.ScanPhase.Failed, "Camera unavailable");
        Assert.Equal(ScanProgress.ScanPhase.Failed, failed.Phase);
        Assert.Equal("Camera unavailable", failed.Message);
        Assert.Null(ScanProgress.TryCreate("bad id"));

        var status = ScanStatus.TryParse(new JsonObject { ["scanId"] = "scan-3", ["status"] = "SCANNING", ["message"] = "hi" });
        Assert.Equal("scanning", status!.Status);
        Assert.Equal("scanning", status.ToJsonObject()["status"]!.GetValue<string>());
    }

    [Fact]
    public void PrivateVaultAes256GcmRoundTripTamperAndWrongKey()
    {
        var key = PrivateVaultCrypto.GenerateKey();
        Assert.Equal(32, key.Length);
        var plaintext = Encoding.UTF8.GetBytes("Recovery codes · top secret");
        var encrypted = PrivateVaultCrypto.Encrypt(plaintext, key);
        Assert.NotEqual(plaintext, encrypted);
        Assert.Equal(plaintext.Length + 12 + 16, encrypted.Length);
        Assert.Equal(plaintext, PrivateVaultCrypto.Decrypt(encrypted, key));
        var tampered = (byte[])encrypted.Clone();
        tampered[^1] ^= 0x01;
        var tamperError = Assert.Throws<PrivateVaultException>(() => PrivateVaultCrypto.Decrypt(tampered, key));
        Assert.Equal(PrivateVaultErrorKind.CorruptVault, tamperError.Kind);
        Assert.Throws<PrivateVaultException>(() => PrivateVaultCrypto.Decrypt(encrypted, PrivateVaultCrypto.GenerateKey()));
        var shortKey = Assert.Throws<PrivateVaultException>(() => PrivateVaultCrypto.Encrypt(plaintext, new byte[3]));
        Assert.Equal(PrivateVaultErrorKind.InvalidKey, shortKey.Kind);
        Assert.Equal(64, PrivateVaultCrypto.Sha256Hex(Encoding.UTF8.GetBytes("abc")).Length);
    }

    [Fact]
    public void PrivateVaultStoreRoundTripPermissionsTraversalAndRestart()
    {
        var root = Path.Combine(Path.GetTempPath(), "sethu-vault-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            var dir = Path.Combine(root, "Vault");
            var key = PrivateVaultCrypto.GenerateKey();
            var store = new PrivateVaultStore(dir, key);

            Assert.Null(PrivateVaultSupport.SanitizeEntryName("../secret.txt"));
            Assert.Null(PrivateVaultSupport.SanitizeEntryName("..\\secret.txt"));
            Assert.Null(PrivateVaultSupport.SanitizeEntryName("/etc/passwd"));
            Assert.Null(PrivateVaultSupport.SanitizeEntryName("C:\\Windows\\win.ini"));
            Assert.Null(PrivateVaultSupport.SanitizeEntryName(".hidden"));
            Assert.Null(PrivateVaultSupport.SanitizeEntryName("bad:name"));
            Assert.Equal("Passport Scan.pdf", PrivateVaultSupport.SanitizeEntryName(" Passport Scan.pdf "));
            var traversalError = Assert.Throws<PrivateVaultException>(() => store.AddEntry("../escape.txt", Encoding.UTF8.GetBytes("x")));
            Assert.Equal(PrivateVaultErrorKind.InvalidEntryName, traversalError.Kind);

            var secret = Encoding.UTF8.GetBytes("Passport number 123-456");
            var entry = store.AddEntry("Passport.txt", secret, DateTimeOffset.FromUnixTimeSeconds(1_700_000_000));
            Assert.Equal(secret.Length, entry.Size);
            Assert.Equal(PrivateVaultCrypto.Sha256Hex(secret), entry.Sha256);
            Assert.Equal(secret, store.DecryptEntry(entry.Id));

            var blobPath = Path.Combine(dir, entry.Id + ".sethuvault");
            var indexPath = Path.Combine(dir, "index.sethuvault");
            Assert.False(File.ReadAllBytes(blobPath).AsSpan().IndexOf(secret) >= 0);
            if (!OperatingSystem.IsWindows())
            {
                Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute, File.GetUnixFileMode(dir));
                Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(blobPath));
                Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(indexPath));
            }

            var target = Path.Combine(root, "real.txt");
            File.WriteAllText(target, "not allowed");
            if (!OperatingSystem.IsWindows())
            {
                var link = Path.Combine(root, "link.txt");
                File.CreateSymbolicLink(link, target);
                var linkError = Assert.Throws<PrivateVaultException>(() => store.AddFile(link));
                Assert.Equal(PrivateVaultErrorKind.InvalidEntryData, linkError.Kind);
            }
            var addedFile = store.AddFile(target);
            Assert.Equal("not allowed", Encoding.UTF8.GetString(store.DecryptEntry(addedFile.Id)));

            var reopened = new PrivateVaultStore(dir, key);
            Assert.Equal(2, reopened.Entries.Count);
            Assert.Equal(secret, reopened.DecryptEntry(entry.Id));
            Assert.Throws<PrivateVaultException>(() => new PrivateVaultStore(dir, PrivateVaultCrypto.GenerateKey()));

            var exported = Path.Combine(root, "exported.txt");
            reopened.ExportEntry(entry.Id, exported);
            Assert.Equal(secret, File.ReadAllBytes(exported));
            if (!OperatingSystem.IsWindows())
                Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(exported));

            reopened.RemoveEntry(addedFile.Id);
            Assert.Single(reopened.Entries);
            Assert.Throws<PrivateVaultException>(() => reopened.DecryptEntry(addedFile.Id));
            var missing = Assert.Throws<PrivateVaultException>(() => reopened.RemoveEntry("not-a-uuid"));
            Assert.Equal(PrivateVaultErrorKind.EntryNotFound, missing.Kind);
        }
        finally { try { Directory.Delete(root, true); } catch { } }
    }

    [Fact]
    public void PrivateVaultKeyStoreRoundTripAndAutoLockBoundary()
    {
        var dir = Path.Combine(Path.GetTempPath(), "sethu-vault-key-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        try
        {
            var keyPath = Path.Combine(dir, "master.key");
            var first = PrivateVaultKeyStore.LoadOrCreate(keyPath);
            Assert.Equal(32, first.Length);
            var second = PrivateVaultKeyStore.LoadOrCreate(keyPath);
            Assert.Equal(first, second);
            if (!OperatingSystem.IsWindows())
                Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(keyPath));
        }
        finally { try { Directory.Delete(dir, true); } catch { } }

        var start = new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero);
        Assert.Equal(TimeSpan.FromMinutes(2), PrivateVaultAutoLock.IdleTimeout);
        Assert.False(PrivateVaultAutoLock.IsExpired(start, start));
        Assert.False(PrivateVaultAutoLock.IsExpired(start, start.AddSeconds(119.999)));
        Assert.True(PrivateVaultAutoLock.IsExpired(start, start.AddSeconds(120)));
        Assert.True(PrivateVaultAutoLock.IsExpired(default, start));
        Assert.False(PrivateVaultAutoLock.IsExpired(start, start.AddSeconds(4), TimeSpan.FromSeconds(5)));
        Assert.True(PrivateVaultAutoLock.IsExpired(start, start.AddSeconds(5), TimeSpan.FromSeconds(5)));
        var freq = System.Diagnostics.Stopwatch.Frequency;
        Assert.False(PrivateVaultAutoLock.IsExpired(1000, 1000 + (long)(119 * freq)));
        Assert.True(PrivateVaultAutoLock.IsExpired(1000, 1000 + (long)(120 * freq) + 1));
    }

    [Fact]
    public void PrivateVaultSyncManifestValidatesNamesChecksumsAndTraversal()
    {
        var secret = Encoding.UTF8.GetBytes("id-card");
        var good = new PrivateVaultEntry(Guid.NewGuid().ToString("D"), "ID Card.txt", secret.Length,
            PrivateVaultCrypto.Sha256Hex(secret), 1_700_000_000_000);
        var manifest = PrivateVaultSyncManifest.TryCreate(new[] { good });
        Assert.NotNull(manifest);
        var parsedManifest = PrivateVaultSyncManifest.TryParse(manifest!.ToJsonObject());
        Assert.NotNull(parsedManifest);
        Assert.Equal(manifest.ManifestChecksum, parsedManifest!.ManifestChecksum);
        Assert.Equal(manifest.Entries, parsedManifest.Entries);
        var traversal = good with { Id = Guid.NewGuid().ToString("D"), Name = "../escape.txt" };
        Assert.Null(PrivateVaultSyncManifest.TryCreate(new[] { traversal }));
        var badChecksum = manifest.ToJsonObject();
        badChecksum["manifestChecksum"] = new string('0', 64);
        Assert.Null(PrivateVaultSyncManifest.TryParse(badChecksum));
        Assert.Null(PrivateVaultSyncManifest.TryCreate(new[] { good with { Id = "not-a-uuid" } }));
        Assert.Null(PrivateVaultSyncManifest.TryCreate(new[] { good with { Sha256 = "xyz" } }));
    }

    [Fact]
    public void AuthApprovalSignatureVerificationExpiryAndReplay()
    {
        using var rsa = RSA.Create(2048);
        var spki = rsa.ExportSubjectPublicKeyInfo();
        var coordinator = new AuthApprovalCoordinator();
        const string peerId = "android-device-00000000000000000";
        var now = new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero);
        var request = coordinator.Begin(peerId, "Unlock Private Vault", "Approve access on PC", now)!;
        Assert.Equal(30_000, request.ExpiresAtMs - now.ToUnixTimeMilliseconds());
        Assert.Equal("Unlock Private Vault", request.ActionTitle);
        Assert.NotNull(AuthApprovalRequest.TryParse(request.ToJsonObject()));
        Assert.Equal(request.Nonce, AuthApprovalRequest.TryParse(request.ToJsonObject())!.Nonce);

        var signature = Convert.ToBase64String(rsa.SignData(request.Proof, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1));
        var approved = coordinator.Complete(request.RequestId, request.Nonce, true, signature, null, peerId, spki, now.AddSeconds(5));
        Assert.True(approved.IsApproved);
        var replay = coordinator.Complete(request.RequestId, request.Nonce, true, signature, null, peerId, spki, now.AddSeconds(5));
        Assert.Equal(AuthApprovalOutcomeKind.Replayed, replay.Kind);

        // Expired request is rejected even with a valid signature.
        var expiring = coordinator.Begin(peerId, "Run Action Deck script", "deploy.sh", now)!;
        var expiringSig = Convert.ToBase64String(rsa.SignData(expiring.Proof, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1));
        var expired = coordinator.Complete(expiring.RequestId, expiring.Nonce, true, expiringSig, null, peerId, spki, now.AddSeconds(30.001));
        Assert.Equal(AuthApprovalOutcomeKind.Expired, expired.Kind);

        // Wrong key signature is rejected.
        using var other = RSA.Create(2048);
        var tampered = coordinator.Begin(peerId, "Unlock Private Vault", "", now)!;
        var foreign = Convert.ToBase64String(other.SignData(tampered.Proof, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1));
        var invalid = coordinator.Complete(tampered.RequestId, tampered.Nonce, true, foreign, null, peerId, spki, now);
        Assert.Equal(AuthApprovalOutcomeKind.InvalidSignature, invalid.Kind);
        Assert.False(AuthApprovalCrypto.VerifyRsaSignature(
            Encoding.UTF8.GetBytes("tampered"), Convert.FromBase64String(foreign), spki));

        // Explicit denial requires no signature.
        var deniedReq = coordinator.Begin(peerId, "Remote lock override", "Lock PC", now)!;
        var denied = coordinator.Complete(deniedReq.RequestId, deniedReq.Nonce, false, "", "Biometric cancelled", peerId, spki, now);
        Assert.Equal(AuthApprovalOutcomeKind.Denied, denied.Kind);
        Assert.Contains("Biometric cancelled", denied.Message);

        // Wrong device or nonce is rejected.
        var mismatch = coordinator.Begin(peerId, "Unlock Private Vault", "", now)!;
        Assert.Equal(AuthApprovalOutcomeKind.InvalidRequest,
            coordinator.Complete(mismatch.RequestId, mismatch.Nonce, true, "", null, "other-device", spki, now).Kind);
        Assert.Equal(AuthApprovalOutcomeKind.InvalidRequest,
            coordinator.Complete(mismatch.RequestId, new string('0', 32), true, "", null, peerId, spki, now).Kind);

        // Pending expiry purges timed-out requests.
        var pending = coordinator.Begin(peerId, "Unlock Private Vault", "", now, TimeSpan.FromSeconds(10))!;
        var expiredList = coordinator.ExpirePending(now.AddSeconds(11));
        Assert.Equal(pending.RequestId, Assert.Single(expiredList).RequestId);
        Assert.Null(coordinator.PendingRequest(pending.RequestId));

        var response = AuthApprovalResponse.TryParse(new JsonObject
        {
            ["requestId"] = request.RequestId, ["nonce"] = request.Nonce, ["approved"] = true, ["signature"] = signature
        });
        Assert.NotNull(response);
        Assert.True(response!.Approved);
        Assert.Equal(response, AuthApprovalResponse.TryParse(response.ToJsonObject()));
    }

    [Fact]
    public void Phase2CapabilitiesAreAdvertised()
    {
        foreach (var capability in new[]
                 {
                     SethuConstants.ScannerCapability, SethuConstants.ScannerRequest, SethuConstants.ScannerStatus,
                     SethuConstants.ScannerResult, SethuConstants.ScannerPage,
                     SethuConstants.PrivateVaultCapability, SethuConstants.PrivateVaultSync,
                     SethuConstants.AuthApprovalCapability, SethuConstants.AuthRequest, SethuConstants.AuthResponse
                 })
        {
            Assert.Contains(capability, SethuPacketTypes.IncomingCapabilities);
            Assert.Contains(capability, SethuPacketTypes.OutgoingCapabilities);
            Assert.Contains(capability, SethuProtocolV1.AllCapabilities);
            Assert.True(NetworkPacket.IsValidType(capability));
        }
        Assert.Equal(SethuProtocolV1.AllCapabilities.Count, SethuProtocolV1.AllCapabilities.Distinct().Count());
    }
}
