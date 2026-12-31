import { Link } from 'react-router-dom';
import { useOS, type OS } from '../hooks/useOS';
import { useReleaseManifest } from '../data/ReleaseManifestContext';
import { primaryArtifact, PLATFORM_META, PLATFORMS, type PlatformKey } from '../data/manifest';
import { BridgePreview } from './BridgePreview';
import { PlatformIcon } from './PlatformIcon';
import {
  ArrowRightIcon,
  ArrowUpRightIcon,
  CheckIcon,
  GitHubIcon,
  LockIcon,
  ShieldIcon,
  SparklesIcon,
  WifiIcon,
} from './Icons';

const GITHUB_URL = 'https://github.com/maker224/sethu';
const base = import.meta.env.BASE_URL;

function platformKeyForOS(os: OS): PlatformKey | null {
  return os === 'macos' || os === 'windows' || os === 'android' ? os : null;
}

export function Hero() {
  const os = useOS();
  const { manifest } = useReleaseManifest();
  const detectedPlatform = platformKeyForOS(os);
  const primaryDownload = detectedPlatform ? primaryArtifact(manifest, detectedPlatform) : null;
  const primaryHref = detectedPlatform ? primaryDownload?.artifact.url || `${base}downloads/` : '#downloads';
  const isExternalPrimary = Boolean(detectedPlatform && primaryDownload);
  const primaryLabel = detectedPlatform ? PLATFORM_META[detectedPlatform].downloadVerb : 'Download Sethu';
  const primarySub = detectedPlatform
    ? `${PLATFORM_META[detectedPlatform].detail} · v${manifest.version}`
    : 'macOS · Windows · Android';

  const quickPlatforms = PLATFORMS.filter((platform) => platform !== detectedPlatform);
  const visibleQuickPlatforms = detectedPlatform ? quickPlatforms : PLATFORMS;

  return (
    <section className="hero" aria-labelledby="hero-title">
      <div className="hero-aurora" aria-hidden="true" />
      <div className="hero-grid-lines" aria-hidden="true" />
      <div className="container hero-grid">
        <div className="hero-copy">
          <p className="eyebrow hero-eyebrow">
            <span className="status-dot" aria-hidden="true" />
            sethu.v1 · Local-first continuity
          </p>
          <h1 id="hero-title" className="hero-title">
            Every device.
            <br />
            One workspace.
            <span className="hero-title-gradient">Nothing in the cloud.</span>
          </h1>
          <p className="hero-lead">
            Sethu connects your <strong>macOS</strong>, <strong>Windows</strong> and <strong>Android</strong> devices
            directly over your own network — clipboard, notifications, files, remote control and camera — with
            end-to-end pinned TLS 1.2. No accounts. No servers. No telemetry.
          </p>

          <div className="hero-cta-row">
            <a
              className="button button-primary button-hero"
              href={primaryHref}
              {...(isExternalPrimary ? { target: '_blank', rel: 'noopener noreferrer' } : {})}
            >
              <span className="button-icon">
                {detectedPlatform ? <PlatformIcon platform={detectedPlatform} size={21} /> : <SparklesIcon size={21} />}
              </span>
              <span className="button-stack">
                <strong>{primaryLabel}</strong>
                <small>{primarySub}</small>
              </span>
              <ArrowRightIcon size={18} className="button-arrow" />
            </a>

            <a className="button button-secondary button-hero" href={GITHUB_URL} target="_blank" rel="noopener noreferrer">
              <GitHubIcon size={19} />
              <span>View on GitHub</span>
              <ArrowUpRightIcon size={15} className="button-external" />
            </a>
          </div>

          <div className="hero-quick-links">
            <span className="hero-quick-label">Other platforms</span>
            {visibleQuickPlatforms.map((platform) => {
              const artifact = primaryArtifact(manifest, platform);
              const label = PLATFORM_META[platform].name;
              const extension = artifact?.key === 'setupExe' ? '.exe' : artifact?.key === 'dmg' ? '.dmg' : artifact?.key === 'apk' ? '.apk' : '';
              return (
                <a
                  key={platform}
                  className="platform-chip"
                  href={artifact?.artifact.url || `${base}downloads/`}
                  {...(artifact ? { target: '_blank', rel: 'noopener noreferrer' } : {})}
                  aria-label={`Download Sethu for ${label}${extension ? ` (${extension})` : ''}`}
                >
                  <PlatformIcon platform={platform} size={15} />
                  <span>{label}</span>
                  {extension ? <span className="platform-chip-ext tabular">{extension}</span> : null}
                </a>
              );
            })}
            <Link className="text-link hero-all-link" to="/downloads">
              All downloads <ArrowRightIcon size={14} />
            </Link>
          </div>

          <ul className="hero-trust-list" aria-label="Product commitments">
            <li>
              <CheckIcon size={15} />
              Open source
            </li>
            <li>
              <CheckIcon size={15} />
              No account required
            </li>
            <li>
              <CheckIcon size={15} />
              Zero telemetry
            </li>
          </ul>
        </div>

        <div className="hero-visual">
          <div className="hero-visual-glow" aria-hidden="true" />
          <BridgePreview />
        </div>
      </div>

      <div className="container">
        <div className="proof-strip glass-panel" aria-label="Sethu at a glance">
          <div className="proof-item">
            <span className="proof-icon">
              <WifiIcon size={18} />
            </span>
            <span className="proof-value tabular">3 platforms</span>
            <span className="proof-label">macOS · Windows · Android</span>
          </div>
          <div className="proof-item">
            <span className="proof-icon">
              <LockIcon size={18} />
            </span>
            <span className="proof-value tabular">0 cloud servers</span>
            <span className="proof-label">Your LAN, Tailscale or relay</span>
          </div>
          <div className="proof-item">
            <span className="proof-icon">
              <ShieldIcon size={18} />
            </span>
            <span className="proof-value tabular">TLS 1.2 pinned</span>
            <span className="proof-label">Mutual auth on every link</span>
          </div>
          <div className="proof-item">
            <span className="proof-icon">
              <SparklesIcon size={18} />
            </span>
            <span className="proof-value tabular">AES-256-GCM</span>
            <span className="proof-label">Private Vault at rest</span>
          </div>
        </div>
      </div>
    </section>
  );
}
