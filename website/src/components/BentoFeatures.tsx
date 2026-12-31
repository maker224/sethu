import type { ReactNode } from 'react';
import {
  CameraIcon,
  ClipboardIcon,
  CursorClickIcon,
  FileTextIcon,
  LockIcon,
  MonitorIcon,
  PhoneIcon,
  QrCodeIcon,
  ScanLineIcon,
  TerminalIcon,
  WifiIcon,
} from './Icons';

function FeatureCard({
  className,
  icon,
  tag,
  title,
  description,
  children,
  foot,
}: {
  className: string;
  icon: ReactNode;
  tag: string;
  title: string;
  description: string;
  children: ReactNode;
  foot: string;
}) {
  return (
    <article className={`feature-card glass-card ${className}`}>
      <div className="feature-top">
        <span className="feature-icon" aria-hidden="true">
          {icon}
        </span>
        <span className="feature-tag mono">{tag}</span>
      </div>
      <h3 className="feature-title">{title}</h3>
      <p className="feature-desc">{description}</p>
      <div className="feature-visual" aria-hidden="true">
        {children}
      </div>
      <p className="feature-foot">{foot}</p>
    </article>
  );
}

function MiniQr() {
  const modules: Array<[number, number]> = [
    [0, 0], [1, 0], [2, 0], [3, 0], [4, 0], [5, 0], [6, 0], [0, 1], [6, 1], [0, 2], [2, 2], [3, 2], [4, 2], [6, 2], [0, 3],
    [2, 3], [4, 3], [6, 3], [0, 4], [2, 4], [3, 4], [4, 4], [6, 4], [0, 5], [6, 5], [0, 6], [1, 6], [2, 6], [3, 6], [4, 6],
    [5, 6], [6, 6], [8, 1], [9, 2], [8, 3], [10, 3], [9, 4], [11, 1], [8, 5], [10, 5], [11, 3], [8, 7], [9, 8], [11, 7],
    [10, 9], [11, 10], [8, 10], [9, 11], [10, 11], [11, 11], [12, 2], [13, 0], [14, 1], [13, 3], [15, 2], [12, 4], [14, 4],
    [15, 5], [13, 5], [12, 6], [14, 7], [15, 8], [13, 8], [12, 10], [14, 10], [15, 11], [16, 0], [17, 2], [16, 3], [18, 1],
    [19, 3], [17, 4], [16, 5], [18, 6], [19, 7], [17, 8], [18, 9], [16, 10], [19, 11], [8, 13], [10, 12], [11, 14], [9, 15],
    [8, 16], [10, 17], [11, 18], [9, 19], [12, 12], [13, 14], [14, 13], [15, 15], [12, 16], [13, 17], [15, 16], [14, 19],
    [12, 19], [16, 13], [17, 14], [19, 13], [16, 16], [18, 17], [19, 18], [17, 19], [16, 18], [18, 15], [14, 15], [10, 14],
  ];
  return (
    <svg viewBox="0 0 20 20" className="mini-qr" role="presentation">
      <rect width="20" height="20" rx="3" fill="#f4f8ff" />
      {modules.map(([x, y]) => (
        <rect key={`${x}-${y}`} x={x} y={y} width="1" height="1" rx="0.18" fill="#081220" />
      ))}
    </svg>
  );
}

export function BentoFeatures() {
  return (
    <section id="features" className="section features-section" aria-labelledby="features-title">
      <div className="container">
        <div className="section-heading">
          <p className="eyebrow">Continuity, reimagined</p>
          <h2 id="features-title" className="section-title">
            Everything your devices should already share.
          </h2>
          <p className="section-lead">
            Sethu turns nearby devices into one quiet system — fast enough to feel native, private enough to stay on
            your network.
          </p>
        </div>

        <div className="bento-grid">
          <FeatureCard
            className="bento-bridge"
            icon={<WifiIcon size={22} />}
            tag="sethu.bridge.metrics"
            title="Spatial Bridge & Context Rules"
            description="See latency, battery and throughput at a glance. Context Rules mirror Do Not Disturb, mute your PC during calls, and lock your phone the moment you step away."
            foot="Live link health · automatic context"
          >
            <div className="bridge-mini">
              <div className="bm-nodes">
                <span className="bm-node">
                  <MonitorIcon size={22} />
                  <em>Mac / PC</em>
                </span>
                <span className="bm-track">
                  <i />
                  <i />
                  <i />
                </span>
                <span className="bm-node">
                  <PhoneIcon size={20} />
                  <em>Android</em>
                </span>
              </div>
              <div className="bm-chips">
                <span className="mini-chip">
                  <i className="chip-dot green" />
                  DND mirroring
                </span>
                <span className="mini-chip">
                  <i className="chip-dot amber" />
                  Call Auto-Mute
                </span>
                <span className="mini-chip">
                  <i className="chip-dot cyan" />
                  Step Away Lock
                </span>
              </div>
            </div>
          </FeatureCard>

          <FeatureCard
            className="bento-otp"
            icon={<ClipboardIcon size={22} />}
            tag="sethu.otp"
            title="Smart Pasteboard & 60s OTP HUD"
            description="Text and links flow both ways with a 20-item timeline. Verification codes surface in a focused HUD and clear themselves after 60 seconds."
            foot="OTPs are never saved to clipboard history"
          >
            <div className="otp-mini">
              <div className="otp-hud">
                <div className="otp-hud-head">
                  <span>Verification code</span>
                  <span className="otp-live">
                    <i />
                    60s
                  </span>
                </div>
                <div className="otp-code tabular">482 913</div>
                <div className="otp-meter">
                  <span />
                </div>
                <div className="otp-hud-foot">Auto-clears from HUD and clipboard</div>
              </div>
            </div>
          </FeatureCard>

          <FeatureCard
            className="bento-drop"
            icon={<QrCodeIcon size={22} />}
            tag="sethu.vault.transfer"
            title="Live Drop, Vault & Guest Drop"
            description="Send files and folders with resumable transfers and checksums. Invite a guest with a QR local web portal that shuts itself down after 15 idle minutes."
            foot="Checksummed transfers · QR local portal"
          >
            <div className="drop-mini">
              <div className="drop-file">
                <span className="drop-file-icon">
                  <FileTextIcon size={20} />
                </span>
                <div className="drop-file-meta">
                  <div className="drop-file-row">
                    <strong>design-system.fig</strong>
                    <span className="tabular">24.8 MB</span>
                  </div>
                  <div className="drop-progress">
                    <span />
                  </div>
                  <div className="drop-file-status">
                    <span>Live Drop · resumable</span>
                    <span>Verified</span>
                  </div>
                </div>
              </div>
              <div className="guest-card">
                <MiniQr />
                <div>
                  <strong>Guest Drop</strong>
                  <span>Scan to open</span>
                  <span className="tabular">auto-off · 15 min</span>
                </div>
              </div>
            </div>
          </FeatureCard>

          <FeatureCard
            className="bento-remote"
            icon={<CursorClickIcon size={22} />}
            tag="sethu.remote.adaptive"
            title="Adaptive Studio Remote & Universal Cursor"
            description="Your phone becomes the controller for whatever app is on screen — trackpad, media deck, presenter clicker or action pad. Hand off the cursor to your phone with one tap."
            foot="Auto-morphs to the active app · Esc ×3 safety release"
          >
            <div className="remote-mini">
              <div className="remote-modes" aria-hidden="true">
                <span className="is-active">Trackpad</span>
                <span>Media</span>
                <span>Presenter</span>
                <span>Actions</span>
              </div>
              <div className="remote-pad">
                <span className="remote-ring ring-outer" />
                <span className="remote-ring ring-inner" />
                <span className="remote-cursor">
                  <CursorClickIcon size={18} />
                </span>
                <span className="remote-hint">Cursor handed off to phone</span>
              </div>
            </div>
          </FeatureCard>

          <FeatureCard
            className="bento-tunnel"
            icon={<TerminalIcon size={22} />}
            tag="sethu.dev.tunnel"
            title="One-Tap Localhost Tunnel & Tab Handoff"
            description="Preview a localhost port on your phone without cables or third-party tunnels. Push an http(s) tab either way and pick it up with a floating Continue pill."
            foot="HTTP + WebSocket pass-through · http(s) links only"
          >
            <div className="tunnel-mini">
              <div className="tunnel-terminal">
                <div className="tunnel-term-bar">
                  <i />
                  <i />
                  <i />
                  <span>dev server</span>
                </div>
                <div className="tunnel-line">
                  <span className="tunnel-prompt">$</span> npm run dev
                  <span className="tunnel-port tabular">localhost:3000</span>
                </div>
                <div className="tunnel-flow">
                  <span className="tunnel-chip">
                    <MonitorIcon size={14} /> localhost
                  </span>
                  <span className="tunnel-arrow">→</span>
                  <span className="tunnel-chip is-phone">
                    <PhoneIcon size={13} /> live preview
                  </span>
                </div>
              </div>
              <div className="handoff-pill">
                <span className="handoff-dot" />
                <span>Continue on desktop</span>
                <span className="handoff-url mono">http://localhost:3000</span>
              </div>
            </div>
          </FeatureCard>

          <FeatureCard
            className="bento-scanner"
            icon={<ScanLineIcon size={22} />}
            tag="sethu.scanner.*"
            title="Document Scanner, Private Vault & Continuity Camera"
            description="Scan multi-page documents with on-device OCR, lock secrets in a biometric AES-256-GCM vault, and preview your phone's camera right on your desktop."
            foot="On-device OCR · encrypted at rest · biometric gate"
          >
            <div className="scanner-mini">
              <div className="scan-frame">
                <span className="scan-corner tl" />
                <span className="scan-corner tr" />
                <span className="scan-corner bl" />
                <span className="scan-corner br" />
                <span className="scan-beam" />
                <div className="scan-paper">
                  <span className="scan-line w76" />
                  <span className="scan-line w58" />
                  <span className="scan-line w68" />
                  <span className="scan-line w42" />
                </div>
              </div>
              <div className="scanner-chips">
                <span className="scanner-chip">
                  <LockIcon size={14} />
                  Private Vault · AES-256-GCM
                </span>
                <span className="scanner-chip">
                  <CameraIcon size={14} />
                  Continuity Camera
                </span>
              </div>
            </div>
          </FeatureCard>
        </div>

        <div className="feature-also">
          <span className="feature-also-label">Also in every build</span>
          <span className="mini-chip">Grouped Focus Feed</span>
          <span className="mini-chip">Phone Biometric Approval</span>
          <span className="mini-chip">Proximity Auto-Wake controls</span>
          <span className="mini-chip">Wireless Audio Bridge controls</span>
          <span className="mini-chip">SFTP Vault sharing</span>
        </div>
      </div>
    </section>
  );
}
