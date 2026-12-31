import { Link } from 'react-router-dom';
import { useReleaseManifest } from '../data/ReleaseManifestContext';
import { PageHero } from '../components/PageHero';
import { DownloadsSection } from '../components/DownloadsSection';
import { ArrowRightIcon, ArrowUpRightIcon, LockIcon, ShieldIcon } from '../components/Icons';

export default function DownloadsPage() {
  const { manifest } = useReleaseManifest();

  return (
    <div className="downloads-page">
      <PageHero
        eyebrow="Downloads · All platforms"
        titleId="downloads-page-title"
        title={
          <>
            Sethu, ready for <span className="text-gradient">every screen.</span>
          </>
        }
        description="Pick your platform, download the latest release and verify its SHA-256. Every artifact below is described by the same release-manifest.json that powers Sethu’s in-app updaters."
      >
        <div className="page-hero-pills">
          <span className="meta-pill">
            <LockIcon size={15} />
            Latest <strong className="tabular">v{manifest.version}</strong>
          </span>
          <span className="meta-pill">
            <ShieldIcon size={15} />
            SHA-256 published for every artifact
          </span>
        </div>
        <div className="page-hero-actions">
          <Link className="button button-secondary button-small" to="/docs">
            Installation guide
            <ArrowRightIcon size={15} />
          </Link>
          <a
            className="button button-secondary button-small"
            href="https://github.com/maker224/sethu/releases"
            target="_blank"
            rel="noopener noreferrer"
          >
            All releases on GitHub
            <ArrowUpRightIcon size={14} />
          </a>
        </div>
      </PageHero>

      <DownloadsSection variant="page" />
    </div>
  );
}
