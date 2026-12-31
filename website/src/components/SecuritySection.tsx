import { Link } from 'react-router-dom';
import { SethuMark } from './Logo';
import {
  AndroidIcon,
  AppleIcon,
  ArrowRightIcon,
  CheckIcon,
  KeyIcon,
  LockIcon,
  RouterIcon,
  ShieldIcon,
  WindowsIcon,
} from './Icons';

const cards = [
  {
    kicker: '01 · Direct network',
    title: 'Direct LAN, Tailscale or your relay.',
    description:
      'Devices find each other on your local network. Away from home, use your own Tailscale tailnet or self-host sethu-relay.py — it forwards encrypted TLS bytes and never holds keys or plaintext.',
    pill: 'No Sethu cloud servers',
    icon: <RouterIcon size={30} />,
  },
  {
    kicker: '02 · Transport',
    title: 'Mutual TLS 1.2 with pinned certificates.',
    description:
      'Pair once with a 6-digit code, then each device pins the other’s certificate. A changed or mismatched certificate is rejected before a single packet is trusted.',
    pill: 'End-to-end encrypted',
    icon: <ShieldIcon size={30} />,
  },
  {
    kicker: '03 · At rest',
    title: 'AES-256-GCM Private Vault.',
    description:
      'Sensitive files are encrypted locally behind biometrics or device credentials. History uses 0600 file permissions, OTPs clear in 60 seconds, and Forget Device purges paired data instantly.',
    pill: 'Biometric-gated · 0600 files',
    icon: <KeyIcon size={30} />,
  },
];

export function SecuritySection() {
  return (
    <section id="security" className="section security-section" aria-labelledby="security-title">
      <div className="container">
        <div className="section-heading section-heading-split">
          <div>
            <p className="eyebrow">Private by architecture</p>
            <h2 id="security-title" className="section-title">
              Your network is the server room.
            </h2>
          </div>
          <p className="section-lead section-lead-right">
            No accounts, no cloud sync, no analytics. Sethu treats your devices as the whole system — and your network
            as the only path between them.
          </p>
        </div>

        <div className="security-grid">
          {cards.map((card) => (
            <article className="security-card glass-card" key={card.kicker}>
              <div className="security-art" aria-hidden="true">
                <span className="security-art-ring ring-a" />
                <span className="security-art-ring ring-b" />
                <span className="security-art-icon">{card.icon}</span>
              </div>
              <p className="security-kicker mono">{card.kicker}</p>
              <h3 className="security-title">{card.title}</h3>
              <p className="security-desc">{card.description}</p>
              <p className="security-pill">
                <CheckIcon size={15} />
                <span>{card.pill}</span>
              </p>
            </article>
          ))}
        </div>

        <div className="architecture-band glass-panel" aria-label="Sethu transport architecture">
          <div className="arch-copy">
            <span className="mono arch-kicker">sethu.v1 transport</span>
            <p>
              <strong>One protocol. No cloud in the middle.</strong> macOS, Windows and Android speak the same
              encrypted envelope over your LAN, Tailscale or self-hosted relay.
            </p>
          </div>

          <div className="arch-flow" role="img" aria-label="macOS and Windows connect to Android through sethu.v1 using pinned TLS 1.2">
            <div className="arch-end">
              <span className="arch-os">
                <AppleIcon size={15} />
                macOS
              </span>
              <span className="arch-os">
                <WindowsIcon size={13} />
                Windows
              </span>
            </div>
            <div className="arch-wire" aria-hidden="true">
              <span className="arch-wire-line" />
              <span className="arch-wire-packet p1" />
              <span className="arch-wire-packet p2" />
              <span className="arch-wire-label">
                <LockIcon size={12} />
                <span className="tabular">TLS 1.2</span>
              </span>
            </div>
            <div className="arch-core">
              <SethuMark size={36} />
              <span>
                <strong className="mono">sethu.v1</strong>
                <small>mutual auth · pinned</small>
              </span>
            </div>
            <div className="arch-wire" aria-hidden="true">
              <span className="arch-wire-line" />
              <span className="arch-wire-packet p1" />
              <span className="arch-wire-packet p2" />
              <span className="arch-wire-label">
                <LockIcon size={12} />
                <span className="tabular">TLS 1.2</span>
              </span>
            </div>
            <div className="arch-end">
              <span className="arch-os">
                <AndroidIcon size={16} />
                Android
              </span>
            </div>
          </div>
        </div>

        <div className="security-foot">
          <Link className="text-link" to="/privacy">
            Read the full privacy policy
            <ArrowRightIcon size={15} />
          </Link>
          <span className="security-foot-note">
            Local files 0600 · OTP auto-clear 60s · Forget Device instant purge
          </span>
        </div>
      </div>
    </section>
  );
}
