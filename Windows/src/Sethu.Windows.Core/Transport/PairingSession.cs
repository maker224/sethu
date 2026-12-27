using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows.Core.Transport;

public enum PairingState { Idle, Requesting, Incoming, Paired, Rejected, TimedOut }

/// <summary>
/// Pairing state machine for one Sethu TLS link. Request carries a timestamp;
/// the verification code is SHA-256(sorted peer SPKI + own SPKI + timestamp).
/// Accept sends pair=true without timestamp; reject/timeout sends pair=false.
/// </summary>
public sealed class PairingSession
{
    private readonly object _lock = new();
    private readonly TransportLink _link;
    private readonly byte[] _localPublicKeySpki;
    private readonly Func<long> _nowSeconds;
    private readonly int _timeoutSeconds;
    private long? _timestamp;
    private DateTimeOffset _deadline;

    public PairingState State { get; private set; } = PairingState.Idle;
    public string PairCode { get; private set; } = "";
    public long? Timestamp { get { lock (_lock) return _timestamp; } }
    public DateTimeOffset? Deadline { get { lock (_lock) return _timestamp is null ? null : _deadline; } }

    public event Action? Changed;
    public event Action<DeviceIdentity>? Paired;
    public event Action? Unpaired;

    public PairingSession(TransportLink link, byte[] localPublicKeySpki, Func<long>? nowSeconds = null, int timeoutSeconds = 30)
    {
        _link = link;
        _localPublicKeySpki = localPublicKeySpki;
        _nowSeconds = nowSeconds ?? (() => DateTimeOffset.UtcNow.ToUnixTimeSeconds());
        _timeoutSeconds = timeoutSeconds;
    }

    public async Task RequestAsync(CancellationToken ct = default)
    {
        if (_link.IsPaired) return;
        long ts;
        lock (_lock)
        {
            if (State is PairingState.Requesting or PairingState.Incoming) return;
            ts = _nowSeconds();
            _timestamp = ts;
            _deadline = DateTimeOffset.UtcNow.AddSeconds(_timeoutSeconds);
            State = PairingState.Requesting;
            PairCode = PairingVerificationCode.Compute(_localPublicKeySpki, _link.PeerPublicKeySpki, ts);
        }
        Changed?.Invoke();
        await _link.SendAsync(new PairRequest(true, ts).ToPacket(), ct).ConfigureAwait(false);
        StartTimeout(ts);
    }

    public async Task HandleAsync(PairRequest request, CancellationToken ct = default)
    {
        if (!request.Pair)
        {
            bool wasPaired = _link.IsPaired;
            bool timedOut;
            lock (_lock)
            {
                timedOut = !wasPaired && State is PairingState.Requesting or PairingState.Incoming
                    && _timestamp is not null && _nowSeconds() >= _timestamp.Value + _timeoutSeconds;
                if (wasPaired)
                {
                    _link.IsPaired = false;
                    State = PairingState.Idle;
                    _timestamp = null;
                    PairCode = "";
                }
                else if (State is PairingState.Requesting or PairingState.Incoming)
                {
                    State = timedOut ? PairingState.TimedOut : PairingState.Rejected;
                    _timestamp = null;
                    PairCode = "";
                }
            }
            if (wasPaired) Unpaired?.Invoke();
            Changed?.Invoke();
            return;
        }

        if (request.Timestamp is { } remoteTs)
        {
            if (!request.IsFresh(_nowSeconds())) return;
            bool incomingNew = false;
            lock (_lock)
            {
                if (_link.IsPaired) return;
                if (State == PairingState.Requesting && _timestamp == remoteTs)
                {
                    // Simultaneous identical request: treat as complete.
                }
                else if (State == PairingState.Incoming && _timestamp == remoteTs)
                {
                    _deadline = DateTimeOffset.UtcNow.AddSeconds(_timeoutSeconds);
                    PairCode = PairingVerificationCode.Compute(_localPublicKeySpki, _link.PeerPublicKeySpki, remoteTs);
                    Changed?.Invoke();
                    return;
                }
                else if (State is PairingState.Idle or PairingState.Rejected or PairingState.TimedOut)
                {
                    _timestamp = remoteTs;
                    _deadline = DateTimeOffset.UtcNow.AddSeconds(_timeoutSeconds);
                    PairCode = PairingVerificationCode.Compute(_localPublicKeySpki, _link.PeerPublicKeySpki, remoteTs);
                    State = PairingState.Incoming;
                    incomingNew = true;
                }
                else
                {
                    return;
                }
            }
            if (incomingNew)
            {
                Changed?.Invoke();
                StartTimeout(remoteTs);
            }
            else
            {
                CompletePairing();
            }
            return;
        }

        // pair=true without timestamp = peer accepted our request.
        bool accepted = false;
        lock (_lock)
        {
            if (State == PairingState.Requesting && !_link.IsPaired) accepted = true;
        }
        if (accepted) CompletePairing();
    }

    public async Task AcceptAsync(CancellationToken ct = default)
    {
        bool canAccept;
        lock (_lock) canAccept = State == PairingState.Incoming && !_link.IsPaired;
        if (!canAccept) return;
        await _link.SendAsync(new PairRequest(true).ToPacket(), ct).ConfigureAwait(false);
        CompletePairing();
    }

    public async Task RejectAsync(CancellationToken ct = default)
    {
        lock (_lock)
        {
            if (State != PairingState.Incoming) return;
            State = PairingState.Rejected;
            _timestamp = null;
            PairCode = "";
        }
        Changed?.Invoke();
        await _link.SendAsync(new PairRequest(false).ToPacket(), ct).ConfigureAwait(false);
    }

    public async Task UnpairAsync(CancellationToken ct = default)
    {
        bool wasPaired = _link.IsPaired;
        lock (_lock)
        {
            _link.IsPaired = false;
            State = PairingState.Idle;
            _timestamp = null;
            PairCode = "";
        }
        if (wasPaired)
        {
            try { await _link.SendAsync(new PairRequest(false).ToPacket(), ct).ConfigureAwait(false); } catch { }
            Unpaired?.Invoke();
        }
        Changed?.Invoke();
    }

    private void CompletePairing()
    {
        lock (_lock)
        {
            if (_link.IsPaired) return;
            _link.IsPaired = true;
            State = PairingState.Paired;
            _timestamp = null;
        }
        Changed?.Invoke();
        Paired?.Invoke(_link.PeerIdentity);
    }

    private void StartTimeout(long timestamp)
    {
        _ = Task.Run(async () =>
        {
            await Task.Delay(_timeoutSeconds * 1000 + 50).ConfigureAwait(false);
            bool timedOut = false;
            lock (_lock)
            {
                if (!_link.IsPaired && _timestamp == timestamp &&
                    State is PairingState.Requesting or PairingState.Incoming &&
                    _nowSeconds() >= timestamp + _timeoutSeconds)
                {
                    State = PairingState.TimedOut;
                    _timestamp = null;
                    PairCode = "";
                    timedOut = true;
                }
            }
            if (!timedOut) return;
            try { await _link.SendAsync(new PairRequest(false).ToPacket()).ConfigureAwait(false); } catch { }
            Changed?.Invoke();
        });
    }
}
