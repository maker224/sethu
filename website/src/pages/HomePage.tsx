import { Link } from 'react-router-dom';
import { Hero } from '../components/Hero';
import { BentoFeatures } from '../components/BentoFeatures';
import { SecuritySection } from '../components/SecuritySection';
import { DownloadsSection } from '../components/DownloadsSection';
import { ArrowRightIcon, GitHubIcon } from '../components/Icons';

function BookOpenIcon({ size = 18 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
      <path d="M12 6.5C10.4 5.2 8.2 4.5 5 4.5v13c3.2 0 5.4.7 7 2 1.6-1.3 3.8-2 7-2v-13c-3.2 0-5.4.7-7 2Z" />
      <path d="M12 6.5v13" />
    </svg>
  );
}

export function HomePage() {
  return (
    <>
      <Hero />
      <BentoFeatures />
      <SecuritySection />
      <DownloadsSection variant="home" />

      <section className="cta-section" aria-labelledby="cta-title">
        <div className="container">
          <div className="cta-card glass-panel">
            <div className="cta-glow" aria-hidden="true" />
            <div className="cta-copy">
              <p className="eyebrow">Open source · local-first</p>
              <h2 id="cta-title" className="cta-title">
                Your devices. Your network. <span className="text-gradient">Your rules.</span>
              </h2>
              <p className="cta-lead">
                Follow the protocol, inspect the code, self-host the relay or contribute a fix. Sethu is built in the
                open — and stays out of your data.
              </p>
            </div>
            <div className="cta-actions">
              <a className="button button-primary" href="https://github.com/maker224/sethu" target="_blank" rel="noopener noreferrer">
                <GitHubIcon size={18} />
                View Sethu on GitHub
                <ArrowRightIcon size={16} />
              </a>
              <Link className="button button-secondary" to="/docs">
                <BookOpenIcon size={18} />
                Quick start guide
              </Link>
            </div>
          </div>
        </div>
      </section>
    </>
  );
}
