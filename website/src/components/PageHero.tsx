import type { ReactNode } from 'react';

interface PageHeroProps {
  eyebrow: string;
  titleId: string;
  title: ReactNode;
  description: ReactNode;
  children?: ReactNode;
}

export function PageHero({ eyebrow, titleId, title, description, children }: PageHeroProps) {
  return (
    <section className="page-hero" aria-labelledby={titleId}>
      <div className="page-hero-glow" aria-hidden="true" />
      <div className="page-hero-grid" aria-hidden="true" />
      <div className="container page-hero-inner">
        <p className="eyebrow">{eyebrow}</p>
        <h1 id={titleId} className="page-hero-title">
          {title}
        </h1>
        <p className="page-hero-lead">{description}</p>
        {children ? <div className="page-hero-extra">{children}</div> : null}
      </div>
    </section>
  );
}
