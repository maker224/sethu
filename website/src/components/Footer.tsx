import { Link } from 'react-router-dom';
import { useReleaseManifest } from '../data/ReleaseManifestContext';
import { Brand } from './Logo';
import { GitHubIcon } from './Icons';

const GITHUB = 'https://github.com/maker224/sethu';

const columns = [
  {
    title: 'Product',
    links: [
      { label: 'Features', href: `${import.meta.env.BASE_URL}#features` },
      { label: 'Security', href: `${import.meta.env.BASE_URL}#security` },
      { label: 'Downloads', to: '/downloads' },
      { label: 'Quick start', to: '/docs' },
    ],
  },
  {
    title: 'Documentation',
    links: [
      { label: 'Privacy policy', to: '/privacy' },
      { label: 'Self-hosting a relay', to: '/docs#relay' },
      { label: 'sethu.v1 protocol', href: `${GITHUB}/blob/main/docs/sethu-protocol.md` },
      { label: 'Release pipeline', href: `${GITHUB}/blob/main/docs/release-pipeline.md` },
    ],
  },
  {
    title: 'Community',
    links: [
      { label: 'GitHub', href: GITHUB },
      { label: 'Releases', href: `${GITHUB}/releases` },
      { label: 'Changelog', href: `${GITHUB}/blob/main/CHANGELOG.md` },
      { label: 'Issues & support', href: `${GITHUB}/issues` },
    ],
  },
];

export function Footer() {
  const { manifest } = useReleaseManifest();
  return (
    <footer className="site-footer">
      <div className="container">
        <div className="footer-grid">
          <div className="footer-brand">
            <Link to="/" className="brand-link">
              <Brand />
            </Link>
            <p className="footer-tagline">
              Local-first continuity for macOS, Windows and Android. Your devices, your network, zero cloud.
            </p>
            <div className="footer-status">
              <span className="status-dot" aria-hidden="true" />
              <span>
                Latest release <strong className="tabular">v{manifest.version}</strong>
              </span>
            </div>
          </div>

          {columns.map((column) => (
            <nav className="footer-column" key={column.title} aria-label={column.title}>
              <h2 className="footer-heading">{column.title}</h2>
              <ul>
                {column.links.map((link) =>
                  'to' in link && link.to ? (
                    <li key={link.label}>
                      <Link to={link.to}>{link.label}</Link>
                    </li>
                  ) : (
                    <li key={link.label}>
                      <a
                        href={link.href}
                        {...(link.href?.startsWith('http') ? { target: '_blank', rel: 'noopener noreferrer' } : {})}
                      >
                        {link.label}
                      </a>
                    </li>
                  ),
                )}
              </ul>
            </nav>
          ))}
        </div>

        <div className="footer-bottom">
          <p>© 2026 Sethu contributors. Open source on GitHub.</p>
          <p className="footer-privacy-note">
            <span className="footer-shield" aria-hidden="true">◆</span>
            No analytics, no cookies, no trackers — ever.
          </p>
          <a className="footer-github" href={GITHUB} target="_blank" rel="noopener noreferrer">
            <GitHubIcon size={17} />
            <span>maker224/sethu</span>
          </a>
        </div>
      </div>
    </footer>
  );
}
