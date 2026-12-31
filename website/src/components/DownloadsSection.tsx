import { useReleaseManifest } from '../data/ReleaseManifestContext';
import {
  formatBytes,
  formatReleaseDate,
  PLATFORM_META,
  PLATFORMS,
  platformArtifacts,
  artifactDownloadLabel,
  type PlatformKey,
} from '../data/manifest';
import { CopyButton } from './CopyButton';
import { GooglePlayBadge } from './GooglePlayBadge';
import { PlatformIcon } from './PlatformIcon';
import { VerifyGuide } from './VerifyGuide';
import { ArrowUpRightIcon, DownloadIcon, FileTextIcon } from './Icons';

function DownloadCard({ platform }: { platform: PlatformKey }) {
  const { manifest } = useReleaseManifest();
  const artifacts = platformArtifacts(manifest, platform);
  const [primary, ...secondary] = artifacts;
  const meta = PLATFORM_META[platform];
  const cardTitleId = `download-${platform}-title`;

  return (
    <article className={`download-card glass-card download-${platform}`} aria-labelledby={cardTitleId}>
      <div className="download-card-head">
        <span className="download-os-icon" aria-hidden="true">
          <PlatformIcon platform={platform} size={25} />
        </span>
        <div className="download-card-title-wrap">
          <h3 id={cardTitleId} className="download-card-title">
            {meta.name}
          </h3>
          <p className="download-card-sub">
            <span className="tabular">{meta.requirement}</span>
            <span aria-hidden="true"> · </span>
            {meta.detail}
          </p>
        </div>
      </div>

      <div className="download-actions">
        {primary ? (
          <div className={`download-primary-row${platform === 'android' ? ' is-android' : ''}`}>
            <a
              className="button button-primary button-download"
              href={primary.artifact.url}
              target="_blank"
              rel="noopener noreferrer"
            >
              <DownloadIcon size={19} />
              <span className="button-download-label">{artifactDownloadLabel(platform, primary.key)}</span>
              <span className="button-download-size tabular">{formatBytes(primary.artifact.size)}</span>
            </a>
            {platform === 'android' ? <GooglePlayBadge /> : null}
          </div>
        ) : (
          <p className="download-unavailable">No artifact is listed in the current manifest.</p>
        )}

        {secondary.length > 0 ? (
          <div className="download-secondary-row">
            {secondary.map((item) => (
              <a
                key={item.key}
                className="button button-soft button-small"
                href={item.artifact.url}
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>{artifactDownloadLabel(platform, item.key)}</span>
                <span className="download-secondary-size tabular">{formatBytes(item.artifact.size)}</span>
              </a>
            ))}
          </div>
        ) : null}
      </div>

      {artifacts.length > 0 ? (
        <div className="artifact-list">
          {artifacts.map((item) => (
            <div className="artifact-block" key={item.key}>
              <div className="artifact-head">
                <div className="artifact-id">
                  <span className="artifact-kind">{item.label}</span>
                  <a
                    className="artifact-name mono"
                    href={item.artifact.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    title={`Download ${item.artifact.name}`}
                  >
                    {item.artifact.name}
                  </a>
                </div>
                <span className="artifact-size tabular">{formatBytes(item.artifact.size)}</span>
              </div>
              <div className="checksum-row">
                <span className="checksum-label mono">SHA-256</span>
                <code className="checksum-hash mono" aria-label={`SHA-256 for ${item.artifact.name}`}>
                  {item.artifact.sha256}
                </code>
                <CopyButton
                  value={item.artifact.sha256}
                  label={`Copy SHA-256 for ${item.artifact.name}`}
                  copiedLabel="Copied"
                  fullLabel
                  className="copy-button-artifact"
                />
              </div>
            </div>
          ))}
        </div>
      ) : null}
    </article>
  );
}

export function DownloadsSection({ variant = 'home' }: { variant?: 'home' | 'page' }) {
  const { manifest, source } = useReleaseManifest();
  const sectionId = variant === 'home' ? 'downloads' : 'download-artifacts';
  const labelledBy = variant === 'home' ? 'downloads-title' : 'downloads-page-title';

  return (
    <section id={sectionId} className={`section downloads-section downloads-${variant}`} aria-labelledby={labelledBy}>
      <div className="container">
        {variant === 'home' ? (
          <div className="section-heading">
            <p className="eyebrow">Download &amp; verify</p>
            <h2 id="downloads-title" className="section-title">
              Get Sethu on your devices.
            </h2>
            <p className="section-lead">
              The latest stable release, rendered from release-manifest.json. Download directly, then match the SHA-256
              before you install.
            </p>
          </div>
        ) : null}

        {variant === 'page' ? (
          <h2 id="downloads-page-heading" className="sr-only">
            Choose your platform
          </h2>
        ) : null}

        <div className="release-bar glass-panel">
          <div className="release-bar-main">
            <span className="release-badge">
              <span className="status-dot" aria-hidden="true" />
              Latest release
            </span>
            <span className="release-version tabular">v{manifest.version}</span>
            <span className="release-meta">
              Released <span className="tabular">{formatReleaseDate(manifest.releaseDate)}</span>
              {manifest.build ? (
                <>
                  <span aria-hidden="true"> · </span>
                  Build <span className="tabular">{manifest.build}</span>
                </>
              ) : null}
            </span>
          </div>
          <div className="release-bar-actions">
            <span className="release-source" title={source === 'live' ? 'Loaded from release-manifest.json' : 'Bundled at build time'}>
              <span className="release-source-dot" aria-hidden="true" />
              <span className="mono">release-manifest.json</span>
            </span>
            <a
              className="text-link text-link-small"
              href={`${import.meta.env.BASE_URL}release-manifest.json`}
              target="_blank"
              rel="noopener noreferrer"
            >
              <FileTextIcon size={14} />
              View manifest
            </a>
            <a className="text-link text-link-small" href={manifest.notesUrl || 'https://github.com/maker224/sethu/releases/latest'} target="_blank" rel="noopener noreferrer">
              Release notes
              <ArrowUpRightIcon size={14} />
            </a>
          </div>
        </div>

        <div className="download-grid">
          {PLATFORMS.map((platform) => (
            <DownloadCard key={platform} platform={platform} />
          ))}
        </div>

        <VerifyGuide />
      </div>
    </section>
  );
}
