import { useEffect, useRef, useState, type MouseEvent } from 'react';
import { ChevronDownIcon } from './Icons';

export interface TocHeading {
  id: string;
  label: string;
  depth: number;
}

function useActiveHeading(headings: TocHeading[]) {
  const [activeId, setActiveId] = useState(headings[0]?.id || '');

  useEffect(() => {
    if (headings.length === 0) return;
    setActiveId(headings[0].id);
    const visible = new Map<string, boolean>();
    const elements = headings
      .map((heading) => document.getElementById(heading.id))
      .filter((element): element is HTMLElement => Boolean(element));

    if (elements.length === 0) return;

    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          visible.set(entry.target.id, entry.isIntersecting);
        }
        if (entries.some((entry) => entry.isIntersecting)) {
          const firstVisible = headings.find((heading) => visible.get(heading.id));
          if (firstVisible) setActiveId(firstVisible.id);
        }
      },
      { rootMargin: '-104px 0px -64% 0px', threshold: 0 },
    );
    elements.forEach((element) => observer.observe(element));
    return () => observer.disconnect();
  }, [headings]);

  return [activeId, setActiveId] as const;
}

export function PageToc({ headings }: { headings: TocHeading[] }) {
  const [activeId, setActiveId] = useActiveHeading(headings);
  const detailsRef = useRef<HTMLDetailsElement>(null);

  const handleClick = (event: MouseEvent<HTMLAnchorElement>, id: string) => {
    setActiveId(id);
    const details = detailsRef.current;
    if (details?.open) {
      // Close the mobile table of contents first, then scroll once the layout
      // has collapsed so the target heading lands under the sticky navbar.
      event.preventDefault();
      details.open = false;
      window.history.replaceState(null, '', `${window.location.pathname}${window.location.search}#${id}`);
      window.requestAnimationFrame(() => {
        const target = document.getElementById(id);
        if (!target) return;
        const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
        target.scrollIntoView({ behavior: reduced ? 'auto' : 'smooth', block: 'start' });
      });
    }
  };

  const list = (
    <ol className="toc-list">
      {headings.map((heading) => (
        <li key={heading.id} className={`toc-item depth-${heading.depth}`}>
          <a
            href={`#${heading.id}`}
            className={`toc-link${activeId === heading.id ? ' is-active' : ''}`}
            aria-current={activeId === heading.id ? 'location' : undefined}
            onClick={(event) => handleClick(event, heading.id)}
          >
            {heading.label}
          </a>
        </li>
      ))}
    </ol>
  );

  return (
    <>
      <aside className="page-toc" aria-label="On this page">
        <div className="toc-card glass-panel">
          <p className="toc-title">On this page</p>
          <nav aria-label="Table of contents">{list}</nav>
        </div>
      </aside>

      <details ref={detailsRef} className="toc-mobile glass-panel">
        <summary>
          <span>On this page</span>
          <ChevronDownIcon size={17} />
        </summary>
        <nav aria-label="Table of contents">{list}</nav>
      </details>
    </>
  );
}
