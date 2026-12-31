import { Link } from 'react-router-dom';
import { ArrowRightIcon } from '../components/Icons';

export default function NotFoundPage() {
  return (
    <section className="not-found" aria-labelledby="not-found-title">
      <div className="container not-found-inner">
        <p className="eyebrow">404 · off the local network</p>
        <h1 id="not-found-title" className="not-found-title">
          This page isn’t on the LAN.
        </h1>
        <p className="not-found-lead">
          The link may be stale or mistyped. Head back to the homepage or jump straight to downloads, docs or the
          privacy policy.
        </p>
        <div className="not-found-actions">
          <Link className="button button-primary" to="/">
            Back to Sethu
            <ArrowRightIcon size={16} />
          </Link>
          <Link className="button button-secondary" to="/downloads">
            Downloads
          </Link>
          <Link className="button button-secondary" to="/docs">
            Docs
          </Link>
        </div>
      </div>
    </section>
  );
}
