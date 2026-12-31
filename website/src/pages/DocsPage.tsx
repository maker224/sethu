import { Link } from 'react-router-dom';
import { useReleaseManifest } from '../data/ReleaseManifestContext';
import { PageHero } from '../components/PageHero';
import { PageToc, type TocHeading } from '../components/Toc';
import { CopyButton } from '../components/CopyButton';
import { PlatformIcon } from '../components/PlatformIcon';
import {
  AlertIcon,
  ArrowRightIcon,
  ArrowUpRightIcon,
  CheckCircleIcon,
  ClipboardIcon,
  FileTextIcon,
  GlobeIcon,
  InfoIcon,
  KeyIcon,
  LockIcon,
  ServerIcon,
  ShieldIcon,
  TerminalIcon,
  WifiIcon,
} from '../components/Icons';

const docsToc: TocHeading[] = [
  { id: 'before-you-start', label: 'Before you start', depth: 2 },
  { id: 'pair', label: 'Pair in 60 seconds', depth: 2 },
  { id: 'permissions', label: 'Permissions, explained', depth: 2 },
  { id: 'relay', label: 'Tailscale & self-hosted relay', depth: 2 },
  { id: 'troubleshooting', label: 'Troubleshooting', depth: 2 },
  { id: 'resources', label: 'Helpful links', depth: 2 },
];

const GITHUB = 'https://github.com/maker224/sethu';
const RELAY_COMMAND = 'python3 scripts/sethu-relay.py --host 0.0.0.0 --port 9443';

const platformRequirements = [
  { platform: 'macos' as const, version: 'macOS 14+', note: 'Universal build for Apple silicon and Intel.' },
  { platform: 'windows' as const, version: 'Windows 10 / 11 x64', note: 'Per-user Setup EXE or MSI; no admin required.' },
  { platform: 'android' as const, version: 'Android 8.0+', note: 'API 26 or newer; direct APK or Google Play.' },
];

const permissionGroups = [
  {
    platform: 'macos' as const,
    heading: 'macOS',
    subtitle: 'System Settings → Privacy & Security',
    items: [
      {
        name: 'Local Network',
        required: true,
        detail: 'Find and connect to paired devices on your LAN. Required for the encrypted link.',
      },
      {
        name: 'Accessibility',
        required: false,
        detail: 'Lets Sethu move the cursor, type and handle remote input / Universal Cursor. Grant it in Privacy & Security → Accessibility. Skip it if you only need clipboard, files and notifications.',
      },
      {
        name: 'Notifications',
        required: false,
        detail: 'Show Focus Feed updates and mirrored phone notifications on the Mac.',
      },
      {
        name: 'Camera & Microphone',
        required: false,
        detail: 'Continuity Camera preview and audio features, only when you start them.',
      },
      {
        name: 'Downloads & Files',
        required: false,
        detail: 'Save files received from paired devices into Downloads or another folder you choose.',
      },
      {
        name: 'Automation',
        required: false,
        detail: 'Control Music or Spotify playback when you use the Adaptive Studio Remote.',
      },
    ],
  },
  {
    platform: 'windows' as const,
    heading: 'Windows',
    subtitle: 'Windows Security & Settings',
    items: [
      {
        name: 'Firewall — Private networks',
        required: true,
        detail: 'When Windows prompts, allow Sethu on Private networks so your phone can reach it. Sethu listens on TCP 1716–1764 and UDP 1716.',
      },
      {
        name: 'Notifications',
        required: false,
        detail: 'Allow notification access in Settings → Privacy & security → Notifications for Focus Feed on the PC; Sethu shows its own toasts when permitted.',
      },
      {
        name: 'Camera & Microphone',
        required: false,
        detail: 'Windows camera/microphone privacy switches apply to Continuity Camera and audio features.',
      },
      {
        name: 'Downloads & Files',
        required: false,
        detail: 'Received files are saved to your Downloads folder or chosen folder. No administrator rights are needed.',
      },
      {
        name: 'Private Vault',
        required: false,
        detail: 'Protected locally with user-scoped DPAPI and Windows Hello where available. Vault files stay in app-private encrypted storage.',
      },
      {
        name: 'Launch at login (optional)',
        required: false,
        detail: 'Choose the “Start Sethu when I sign in” task in Setup EXE, or leave the LaunchAtLogin MSI feature unselected.',
      },
    ],
  },
  {
    platform: 'android' as const,
    heading: 'Android',
    subtitle: 'Settings → Apps → Sethu',
    items: [
      {
        name: 'Notification Access',
        required: false,
        detail: 'Mirror grouped notifications to Focus Feed, send quick replies, dismiss in sync and detect OTPs for the Smart OTP HUD. Settings → Notification access → Sethu.',
      },
      {
        name: 'Wi-Fi / Local Network & Battery',
        required: true,
        detail: 'Discover and keep the encrypted link alive on your LAN. Allow Sethu to ignore battery optimization if you want reliable background sync.',
      },
      {
        name: 'Accessibility Service',
        required: false,
        detail: 'Remote screen lock (Step Away / Lock Device) and the Universal Cursor overlay. Sethu does not retrieve window content; a floating indicator and one-tap Stop are shown while active. Settings → Accessibility → Sethu.',
      },
      {
        name: 'SMS · Call Log · Contacts',
        required: false,
        detail: 'Optional. Mirrors SMS, sends replies and call activity, powers Call Auto-Mute and matches contacts for caller ID. Grant the Android runtime prompts only if you use these features.',
      },
      {
        name: 'Camera & Microphone',
        required: false,
        detail: 'Document Scanner capture + on-device OCR, Continuity Camera preview and audio features. Android shows a runtime permission prompt.',
      },
      {
        name: 'All files access',
        required: false,
        detail: 'Optional. Share a chosen folder over SFTP and handle files outside app storage. Private Vault is excluded from SFTP and Guest Drop.',
      },
      {
        name: 'Install unknown apps',
        required: false,
        detail: 'Only for optional in-app APK self-updates you explicitly start. Every update is SHA-256 verified before install.',
      },
    ],
  },
];

const faqs = [
  {
    question: 'My devices don’t discover each other',
    answer: (
      <>
        <p>
          Make sure both devices are on the same Wi‑Fi/LAN and that the router isn’t using guest or AP isolation. Allow
          multicast/broadcast on the network, and check that Sethu is allowed through the Windows firewall on{' '}
          <strong>Private</strong> networks.
        </p>
        <p>
          If discovery stays empty, choose <strong>Add device by IP</strong> and enter the other device’s LAN address
          (for example <span className="mono">192.168.1.42</span>). Sethu tries TCP ports 1716–1764 and UDP 1716. On
          Android, set Sethu’s battery usage to <strong>Unrestricted</strong> if background discovery is unreliable.
        </p>
      </>
    ),
  },
  {
    question: 'Windows Firewall blocked the connection',
    answer: (
      <>
        <p>
          Open Windows Security → Firewall &amp; network protection → Allow an app through firewall, enable <strong>Sethu</strong>{' '}
          for <strong>Private</strong> networks only, and set your home Wi‑Fi profile to Private. The per-user installer
          places Sethu under <span className="mono">%LOCALAPPDATA%\Programs\Sethu</span> — no administrator rights are
          required.
        </p>
        <p>
          If you manage rules manually, allow inbound TCP <span className="mono">1716–1764</span> and UDP{' '}
          <span className="mono">1716</span> for Sethu on Private networks.
        </p>
      </>
    ),
  },
  {
    question: 'macOS Local Network, Accessibility or Gatekeeper prompts',
    answer: (
      <>
        <p>
          <strong>Local Network</strong> is required for discovery and should be enabled in System Settings → Privacy &amp;
          Security → Local Network. <strong>Accessibility</strong> is only needed for Universal Cursor and remote input;
          enable Sethu there if those controls don’t respond, then try again.
        </p>
        <p>
          If a local unsigned DMG shows Apple’s “unidentified developer” warning, right-click Sethu.app → Open, or use
          System Settings → Privacy &amp; Security → Open Anyway. Releases signed with a Developer ID do not show this
          warning.
        </p>
      </>
    ),
  },
  {
    question: 'Pairing code doesn’t match or expires',
    answer: (
      <>
        <p>
          Start a fresh Pair action on both devices and compare the 6-digit code shown on each screen. The code includes
          a timestamp window, so both devices’ clocks should be roughly correct. Cancel and retry if the code changes or
          the attempt times out.
        </p>
        <p>
          Remove stale or duplicate device entries first (Forget Device / Unpair), then pair again — manually by IP if
          discovery is blocked.
        </p>
      </>
    ),
  },
  {
    question: 'Focus Feed or OTP HUD is empty',
    answer: (
      <>
        <p>
          On Android, open Settings → Notification access and enable <strong>Sethu</strong>. Reopen the app (or toggle
          access off/on) so it rebinds to the notification listener. On macOS, allow Sethu notifications in System
          Settings → Notifications.
        </p>
        <p>
          OTPs clear from the HUD and clipboard after 60 seconds by design and are never written to pasteboard history.
          To test quickly, send yourself a verification code while both devices are connected.
        </p>
      </>
    ),
  },
  {
    question: 'Clipboard or remote controls don’t respond',
    answer: (
      <>
        <p>
          Confirm the Bridge shows <strong>Connected</strong> and Smart Pasteboard / the relevant service is enabled on
          both devices. On Android, open Sethu once after a reboot so background clipboard and listener services can
          start; disable battery optimization for reliable background delivery.
        </p>
        <p>
          Universal Cursor needs the Android Accessibility Service and, on macOS, Accessibility permission. Remote
          audio and camera features also need the OS camera/microphone permission on each side.
        </p>
      </>
    ),
  },
  {
    question: 'The link keeps dropping or reconnecting',
    answer: (
      <>
        <p>
          Update both devices to the latest release (networking fixes from 1.1.27 onward resolve TLS fragmentation
          reconnect loops), then reconnect on the same Wi‑Fi. Avoid pairing the same computer twice; remove old entries
          with Forget Device.
        </p>
        <p>
          Away from home, use Tailscale or a relay you host — see <a href="#relay">Tailscale &amp; self-hosted relay</a>.
        </p>
      </>
    ),
  },
  {
    question: 'How do I remove paired data?',
    answer: (
      <>
        <p>
          Use <strong>Forget Device</strong> in Sethu to immediately purge paired trust, feed notifications and
          thumbnails, clipboard history, Handoff queue, transfer history and pending resume records for that peer.
          Private Vault files remain local-only until you delete them or clear app data.
        </p>
        <p>
          Uninstalling or clearing app storage removes all local Sethu data and keys from that device. Read the full{' '}
          <Link to="/privacy">privacy policy</Link> for retention details.
        </p>
      </>
    ),
  },
];

export default function DocsPage() {
  const { manifest } = useReleaseManifest();

  return (
    <>
      <PageHero
        eyebrow="Documentation · Quick start"
        titleId="docs-title"
        title={
          <>
            From download to paired in <span className="text-gradient">60 seconds.</span>
          </>
        }
        description="Bring macOS, Windows and Android onto one encrypted local link — then extend it across networks with Tailscale or a relay you host."
      >
        <div className="page-hero-pills">
          <span className="meta-pill">
            <LockIcon size={15} />
            <span className="tabular">v{manifest.version}</span> quick start
          </span>
          <span className="meta-pill">
            <WifiIcon size={15} />
            6-digit pairing
          </span>
          <span className="meta-pill">
            <ShieldIcon size={15} />
            Pinned TLS 1.2
          </span>
        </div>
        <div className="page-hero-actions">
          <Link className="button button-primary button-small" to="/downloads">
            Download Sethu
            <ArrowRightIcon size={15} />
          </Link>
          <Link className="button button-secondary button-small" to="/privacy">
            <ShieldIcon size={16} />
            Privacy policy
          </Link>
        </div>
      </PageHero>

      <section className="legal-section docs-section" aria-label="Sethu quick start and self-hosting">
        <div className="container page-layout">
          <PageToc headings={docsToc} />

          <div className="page-main docs-main">
            <section id="before-you-start" className="doc-section">
              <p className="doc-kicker mono">01 · before you start</p>
              <h2>Two devices, one network, no account.</h2>
              <p className="doc-lead">
                Install Sethu on two devices that can reach each other on the same Wi‑Fi/LAN — usually an Android phone
                paired with a Mac or Windows PC. Everything works without signing in.
              </p>
              <div className="requirement-grid">
                {platformRequirements.map((item) => (
                  <div className="requirement-card glass-panel" key={item.platform}>
                    <span className="requirement-icon" aria-hidden="true">
                      <PlatformIcon platform={item.platform} size={20} />
                    </span>
                    <div>
                      <strong>{item.version}</strong>
                      <p>{item.note}</p>
                    </div>
                  </div>
                ))}
              </div>
              <div className="callout">
                <InfoIcon size={18} />
                <p>
                  <strong>Pair on the same LAN first.</strong> Once both devices trust each other, switching to
                  Tailscale or a self-hosted relay for remote networks is quick — see{' '}
                  <a href="#relay">Tailscale &amp; self-hosted relay</a>.
                </p>
              </div>
            </section>

            <section id="pair" className="doc-section">
              <p className="doc-kicker mono">02 · pairing</p>
              <h2>Pair in 60 seconds.</h2>
              <p className="doc-lead">
                Sethu discovers nearby devices automatically and uses a one-time verification code to pin each
                certificate.
              </p>
              <ol className="doc-steps">
                <li>
                  <span className="step-number tabular">1</span>
                  <div>
                    <h3>Install Sethu on both devices</h3>
                    <p>
                      Grab the latest build from the <Link to="/downloads">download hub</Link> — macOS{' '}
                      <span className="mono">.dmg</span>, Windows Setup <span className="mono">.exe</span> /{' '}
                      <span className="mono">.msi</span>, Android <span className="mono">.apk</span> or Google Play.
                      Open both apps.
                    </p>
                  </div>
                </li>
                <li>
                  <span className="step-number tabular">2</span>
                  <div>
                    <h3>Join the same Wi‑Fi / LAN</h3>
                    <p>
                      Make sure client-to-client traffic is allowed (guest Wi‑Fi or AP isolation blocks device
                      discovery). This is also the simplest time to accept macOS Local Network, Windows Firewall
                      (Private networks) and Android Wi‑Fi prompts.
                    </p>
                  </div>
                </li>
                <li>
                  <span className="step-number tabular">3</span>
                  <div>
                    <h3>Find the other device</h3>
                    <p>
                      Sethu discovers nearby peers automatically. If it doesn’t appear, open{' '}
                      <strong>Add device by IP</strong> and enter the other device’s LAN address (Sethu tries TCP
                      1716–1764).
                    </p>
                  </div>
                </li>
                <li>
                  <span className="step-number tabular">4</span>
                  <div>
                    <h3>Compare the 6-digit code</h3>
                    <p>
                      Start <strong>Pair</strong> on one device. Both screens show a 6-digit verification code — make
                      sure they match, then accept on both devices.
                    </p>
                    <div className="pair-code-visual" aria-label="Example pairing code 482 913">
                      <span className="pair-code-label">Verification code</span>
                      <span className="pair-code tabular">482 913</span>
                      <span className="pair-code-note">
                        <CheckCircleIcon size={14} /> Matches on both screens
                      </span>
                    </div>
                  </div>
                </li>
                <li>
                  <span className="step-number tabular">5</span>
                  <div>
                    <h3>Done — certificates are pinned</h3>
                    <p>
                      Sethu completes mutual TLS 1.2, pins each device’s certificate, and reconnects automatically.
                      Mismatched certificates are rejected before any data is trusted.
                    </p>
                  </div>
                </li>
              </ol>
              <div className="callout callout-warn">
                <AlertIcon size={18} />
                <p>
                  If the two codes differ or the request times out, cancel and start a fresh pairing attempt. Remove
                  stale device entries with <strong>Forget Device / Unpair</strong> first.
                </p>
              </div>
            </section>

            <section id="permissions" className="doc-section">
              <p className="doc-kicker mono">03 · permissions</p>
              <h2>Permissions, explained.</h2>
              <p className="doc-lead">
                Every sensitive permission is optional and tied to the feature that needs it. Grant only what you
                want; you can revoke access in your operating system settings at any time.
              </p>
              <div className="permission-groups">
                {permissionGroups.map((group) => (
                  <div className="permission-group glass-panel" key={group.platform}>
                    <div className="permission-group-head">
                      <span className="permission-group-icon" aria-hidden="true">
                        <PlatformIcon platform={group.platform} size={20} />
                      </span>
                      <div>
                        <h3>{group.heading}</h3>
                        <p>{group.subtitle}</p>
                      </div>
                    </div>
                    <ul className="permission-list">
                      {group.items.map((item) => (
                        <li className="permission-item" key={item.name}>
                          <div className="permission-item-head">
                            <strong>{item.name}</strong>
                            <span className={`permission-badge${item.required ? ' is-required' : ''}`}>
                              {item.required ? 'Required' : 'Optional'}
                            </span>
                          </div>
                          <p>{item.detail}</p>
                        </li>
                      ))}
                    </ul>
                  </div>
                ))}
              </div>
              <p className="doc-small">
                Full permission justifications, including Google Play declarations, live in the{' '}
                <Link to="/privacy">privacy policy</Link>.
              </p>
            </section>

            <section id="relay" className="doc-section">
              <p className="doc-kicker mono">04 · cross-network</p>
              <h2>Tailscale &amp; self-hosted relay.</h2>
              <p className="doc-lead">
                When your devices aren’t on the same LAN, give them a path that you control. Sethu keeps its own mutual
                TLS 1.2 and pinned certificates end-to-end — Tailscale or the relay only carries encrypted bytes.
              </p>

              <div className="relay-options">
                <article className="relay-option glass-panel">
                  <div className="relay-option-head">
                    <span className="relay-icon" aria-hidden="true">
                      <GlobeIcon size={22} />
                    </span>
                    <div>
                      <span className="mono relay-tag">Option A</span>
                      <h3>Tailscale — no server to manage</h3>
                    </div>
                  </div>
                  <ol className="relay-steps">
                    <li>
                      Install <strong>Tailscale</strong> on the phone and the computer, then sign both in to the same
                      tailnet.
                    </li>
                    <li>
                      Pair once while both devices are on the same Wi‑Fi/LAN so certificates are pinned.
                    </li>
                    <li>
                      If LAN discovery doesn’t cross subnets, add the other device’s Tailscale IP (
                      <span className="mono">100.x.y.z</span>) via <strong>Add device by IP</strong>.
                    </li>
                    <li>
                      Sethu continues to run its own pinned TLS inside the tailnet. Keep Tailscale connected in the
                      background for remote links.
                    </li>
                  </ol>
                  <p className="relay-note">
                    Works for remote sync and file transfers. No port forwarding required.
                  </p>
                </article>

                <article className="relay-option glass-panel">
                  <div className="relay-option-head">
                    <span className="relay-icon" aria-hidden="true">
                      <ServerIcon size={22} />
                    </span>
                    <div>
                      <span className="mono relay-tag">Option B</span>
                      <h3>Self-hosted <span className="mono">sethu-relay.py</span></h3>
                    </div>
                  </div>
                  <p className="relay-desc">
                    A small Python 3 TCP splicer with no third-party dependencies. It pairs two devices by an opaque
                    room key and forwards their TLS stream byte-for-byte — it never sees keys, accounts or plaintext.
                  </p>
                  <div className="code-card relay-code-card">
                    <div className="code-card-head">
                      <span className="code-card-title">
                        <TerminalIcon size={15} /> On your VPS or home server
                      </span>
                      <CopyButton value={RELAY_COMMAND} label="Copy relay command" fullLabel />
                    </div>
                    <pre className="code-block" tabIndex={0} aria-label="Run the self-hosted Sethu relay">
                      <code>
                        <span className="code-dim">$</span> {RELAY_COMMAND}
                      </code>
                    </pre>
                  </div>
                  <ol className="relay-steps">
                    <li>
                      Deploy on any host with a public TCP port (VPS, a TCP service, or a home server with port
                      forwarding). The default port is <span className="mono">9443</span>. No TLS certificate is needed
                      on the relay — Sethu encrypts end-to-end.
                    </li>
                    <li>
                      Open that TCP port in your firewall/security group. Add <span className="mono">-v</span> for
                      connection logs while testing.
                    </li>
                    <li>
                      Pair once on LAN/Tailscale. Then enter the same relay address in{' '}
                      <strong>Settings → Remote Sync</strong> on both devices, for example{' '}
                      <span className="mono">relay://relay.example.com:9443</span> or{' '}
                      <span className="mono">relay.example.com:9443</span>.
                    </li>
                    <li>
                      Wait for the next reconnect (Android retries outbound automatically). Remote sync and controls
                      then flow through your relay.
                    </li>
                  </ol>
                  <p className="relay-note relay-note-warn">
                    Remote sync and controls can traverse the relay; file transfers require LAN or Tailscale. The relay
                    operator can see connection metadata and IP addresses, so run it only on infrastructure you trust.
                  </p>
                </article>
              </div>

              <div className="callout">
                <ShieldIcon size={18} />
                <p>
                  <strong>Privacy reminder:</strong> neither Tailscale nor the relay changes Sethu’s encryption. Every
                  packet is still protected by mutual TLS 1.2 with pinned certificates.{' '}
                  <a href={`${GITHUB}/blob/main/scripts/sethu-relay.py`} target="_blank" rel="noopener noreferrer">
                    Read the relay source
                  </a>
                  .
                </p>
              </div>
            </section>

            <section id="troubleshooting" className="doc-section">
              <p className="doc-kicker mono">05 · troubleshooting</p>
              <h2>Troubleshooting.</h2>
              <p className="doc-lead">Quick fixes for the most common local-network and permission questions.</p>
              <div className="faq-list">
                {faqs.map((faq, index) => (
                  <details className="faq-item glass-panel" key={faq.question} open={index === 0}>
                    <summary>
                      <span>{faq.question}</span>
                      <span className="faq-plus" aria-hidden="true">
                        +
                      </span>
                    </summary>
                    <div className="faq-answer">{faq.answer}</div>
                  </details>
                ))}
              </div>
            </section>

            <section id="resources" className="doc-section">
              <p className="doc-kicker mono">06 · keep exploring</p>
              <h2>Helpful links.</h2>
              <div className="resource-grid">
                <a className="resource-card glass-panel" href={`${GITHUB}/blob/main/docs/sethu-protocol.md`} target="_blank" rel="noopener noreferrer">
                  <span className="resource-icon">
                    <KeyIcon size={19} />
                  </span>
                  <span>
                    <strong>sethu.v1 protocol</strong>
                    <small>Packet catalogue, pairing math and security model</small>
                  </span>
                  <ArrowUpRightIcon size={15} />
                </a>
                <a className="resource-card glass-panel" href={`${GITHUB}/releases`} target="_blank" rel="noopener noreferrer">
                  <span className="resource-icon">
                    <FileTextIcon size={19} />
                  </span>
                  <span>
                    <strong>Releases &amp; changelog</strong>
                    <small>All builds, release notes and SHA256SUMS</small>
                  </span>
                  <ArrowUpRightIcon size={15} />
                </a>
                <a className="resource-card glass-panel" href={`${GITHUB}/issues`} target="_blank" rel="noopener noreferrer">
                  <span className="resource-icon">
                    <ClipboardIcon size={19} />
                  </span>
                  <span>
                    <strong>Issues &amp; support</strong>
                    <small>Report a bug or ask a setup question</small>
                  </span>
                  <ArrowUpRightIcon size={15} />
                </a>
                <a className="resource-card glass-panel" href={`${GITHUB}/blob/main/scripts/sethu-relay.py`} target="_blank" rel="noopener noreferrer">
                  <span className="resource-icon">
                    <TerminalIcon size={19} />
                  </span>
                  <span>
                    <strong>sethu-relay.py</strong>
                    <small>Source for the self-hosted TCP splicer</small>
                  </span>
                  <ArrowUpRightIcon size={15} />
                </a>
              </div>
              <div className="legal-foot glass-panel docs-foot">
                <div>
                  <strong>Still stuck?</strong>
                  <p>Check the privacy policy for permission details, then open an issue with your OS versions and logs.</p>
                </div>
                <a className="button button-soft button-small" href={`${GITHUB}/issues`} target="_blank" rel="noopener noreferrer">
                  Open an issue
                  <ArrowUpRightIcon size={14} />
                </a>
              </div>
            </section>
          </div>
        </div>
      </section>
    </>
  );
}
