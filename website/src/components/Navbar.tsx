import { useEffect, useState } from 'react';
import { Link, NavLink, useLocation } from 'react-router-dom';
import { Brand } from './Logo';
import { CloseIcon, GitHubIcon, MenuIcon } from './Icons';

const base = import.meta.env.BASE_URL;
const GITHUB_URL = 'https://github.com/maker224/sethu';

const routeLinks = [
  { to: '/downloads', label: 'Downloads' },
  { to: '/docs', label: 'Docs' },
  { to: '/privacy', label: 'Privacy' },
];

export function Navbar() {
  const [open, setOpen] = useState(false);
  const location = useLocation();

  useEffect(() => {
    setOpen(false);
  }, [location.pathname, location.hash]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setOpen(false);
    };
    window.addEventListener('keydown', onKeyDown);
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      window.removeEventListener('keydown', onKeyDown);
      document.body.style.overflow = previousOverflow;
    };
  }, [open]);

  const closeMenu = () => setOpen(false);

  return (
    <header className="site-header">
      <div className="container nav-shell">
        <Link to="/" className="brand-link" onClick={closeMenu}>
          <Brand />
        </Link>

        <nav className="desktop-nav" aria-label="Primary">
          <a className="nav-link" href={`${base}#features`}>
            Features
          </a>
          <a className="nav-link" href={`${base}#security`}>
            Security
          </a>
          {routeLinks.map((link) => (
            <NavLink
              key={link.to}
              to={link.to}
              className={({ isActive }) => `nav-link${isActive ? ' is-active' : ''}`}
            >
              {link.label}
            </NavLink>
          ))}
          <a className="nav-github" href={GITHUB_URL} target="_blank" rel="noopener noreferrer">
            <GitHubIcon size={17} />
            <span>GitHub</span>
          </a>
        </nav>

        <button
          type="button"
          className="nav-toggle"
          aria-label={open ? 'Close navigation menu' : 'Open navigation menu'}
          aria-expanded={open}
          aria-controls="mobile-navigation"
          onClick={() => setOpen((value) => !value)}
        >
          {open ? <CloseIcon size={22} /> : <MenuIcon size={22} />}
        </button>
      </div>

      {open ? (
        <>
          <button type="button" className="mobile-backdrop" aria-label="Close navigation menu" onClick={closeMenu} tabIndex={-1} />
          <nav id="mobile-navigation" className="mobile-menu glass-panel" aria-label="Mobile primary">
            <a className="mobile-link" href={`${base}#features`} onClick={closeMenu}>
              Features
            </a>
            <a className="mobile-link" href={`${base}#security`} onClick={closeMenu}>
              Security
            </a>
            {routeLinks.map((link) => (
              <NavLink
                key={link.to}
                to={link.to}
                className={({ isActive }) => `mobile-link${isActive ? ' is-active' : ''}`}
                onClick={closeMenu}
              >
                {link.label}
              </NavLink>
            ))}
            <a className="mobile-link mobile-github" href={GITHUB_URL} target="_blank" rel="noopener noreferrer" onClick={closeMenu}>
              <GitHubIcon size={18} />
              <span>GitHub</span>
            </a>
          </nav>
        </>
      ) : null}
    </header>
  );
}
