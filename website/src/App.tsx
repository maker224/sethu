import { useEffect } from 'react';
import { Route, Routes, useLocation } from 'react-router-dom';
import { ReleaseManifestProvider } from './data/ReleaseManifestContext';
import { Navbar } from './components/Navbar';
import { Footer } from './components/Footer';
import { HomePage } from './pages/HomePage';
import NotFoundPage from './pages/NotFoundPage';
import PrivacyPage from './pages/PrivacyPage';
import DocsPage from './pages/DocsPage';
import DownloadsPage from './pages/DownloadsPage';

function ScrollManager() {
  const { pathname, hash } = useLocation();

  useEffect(() => {
    if (!hash) {
      window.scrollTo(0, 0);
      return;
    }
    const id = decodeURIComponent(hash.slice(1));
    if (!id) return;
    const prefersReduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let attempts = 0;
    let interval: number | null = null;

    const scrollToTarget = () => {
      const target = document.getElementById(id);
      if (!target) return false;
      target.scrollIntoView({ behavior: prefersReduced ? 'auto' : 'smooth', block: 'start' });
      return true;
    };

    const raf = window.requestAnimationFrame(() => {
      if (scrollToTarget()) return;
      interval = window.setInterval(() => {
        attempts += 1;
        if (scrollToTarget() || attempts >= 24) {
          if (interval !== null) window.clearInterval(interval);
        }
      }, 50);
    });

    return () => {
      window.cancelAnimationFrame(raf);
      if (interval !== null) window.clearInterval(interval);
    };
  }, [pathname, hash]);

  return null;
}

export default function App() {
  return (
    <ReleaseManifestProvider>
      <div className="site-backdrop" aria-hidden="true">
        <span className="site-backdrop-orb orb-one" />
        <span className="site-backdrop-orb orb-two" />
        <span className="site-backdrop-orb orb-three" />
        <span className="site-backdrop-noise" />
      </div>
      <ScrollManager />
      <Navbar />
      <main id="main-content" tabIndex={-1}>
        <Routes>
          <Route path="/" element={<HomePage />} />
          <Route path="/downloads" element={<DownloadsPage />} />
          <Route path="/privacy" element={<PrivacyPage />} />
          <Route path="/docs" element={<DocsPage />} />
          <Route path="*" element={<NotFoundPage />} />
        </Routes>
      </main>
      <Footer />
    </ReleaseManifestProvider>
  );
}
