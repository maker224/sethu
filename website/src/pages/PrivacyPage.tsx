import type { ReactElement, ReactNode } from 'react';
import ReactMarkdown, { type Components } from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { Link } from 'react-router-dom';
import { privacyDoc, slugifyHeading } from '../content/privacy';
import { PageHero } from '../components/PageHero';
import { PageToc } from '../components/Toc';
import {
  ArrowRightIcon,
  ArrowUpRightIcon,
  CalendarIcon,
  FileTextIcon,
  LockIcon,
  ShieldIcon,
} from '../components/Icons';

const headingIdByLabel = new Map(privacyDoc.headings.map((heading) => [heading.label, heading.id]));

function textFromChildren(value: ReactNode): string {
  if (typeof value === 'string' || typeof value === 'number') return String(value);
  if (Array.isArray(value)) return value.map(textFromChildren).join('');
  if (value && typeof value === 'object' && 'props' in value) {
    return textFromChildren((value as ReactElement<{ children?: ReactNode }>).props.children);
  }
  return '';
}

function headingComponent(Tag: 'h2' | 'h3') {
  return function MarkdownHeading({ children }: { children?: ReactNode }) {
    const text = textFromChildren(children).replace(/\s+/g, ' ').trim();
    const id = headingIdByLabel.get(text) || slugifyHeading(text);
    return (
      <Tag id={id}>
        {children}
        <a className="heading-anchor" href={`#${id}`} aria-label={`Link to ${text}`}>
          #
        </a>
      </Tag>
    );
  };
}

const markdownComponents: Components = {
  h2: headingComponent('h2'),
  h3: headingComponent('h3'),
  a: ({ href, children }) => {
    const external = Boolean(href && /^https?:\/\//.test(href));
    return (
      <a href={href} {...(external ? { target: '_blank', rel: 'noopener noreferrer' } : {})}>
        {children}
        {external ? <ArrowUpRightIcon size={13} className="inline-link-icon" /> : null}
      </a>
    );
  },
  table: ({ children }) => (
    <div className="prose-table-wrap">
      <table>{children}</table>
    </div>
  ),
};

export default function PrivacyPage() {
  const { headings, body, effectiveDate, appliesTo } = privacyDoc;

  return (
    <>
      <PageHero
        eyebrow="Legal · Local-first by design"
        titleId="privacy-title"
        title={
          <>
            Privacy, by <span className="text-gradient">architecture.</span>
          </>
        }
        description="The plain-English policy for Sethu on macOS, Windows and Android. Zero cloud, zero telemetry, no ad SDKs, and sensitive permissions that only switch on when you choose them."
      >
        <div className="page-hero-pills">
          <span className="meta-pill">
            <CalendarIcon size={15} />
            Effective <strong className="tabular">{effectiveDate || '2026-12-31'}</strong>
          </span>
          <span className="meta-pill">
            <LockIcon size={15} />
            TLS 1.2 · AES-256-GCM
          </span>
          <span className="meta-pill">
            <ShieldIcon size={15} />
            Zero telemetry
          </span>
        </div>
        <div className="page-hero-actions">
          <a
            className="button button-secondary button-small"
            href="https://github.com/maker224/sethu/blob/main/PRIVACY_POLICY.md"
            target="_blank"
            rel="noopener noreferrer"
          >
            <FileTextIcon size={16} />
            Source on GitHub
            <ArrowUpRightIcon size={14} />
          </a>
          <Link className="text-link" to="/docs">
            Quick start &amp; permissions
            <ArrowRightIcon size={14} />
          </Link>
        </div>
      </PageHero>

      <section className="legal-section" aria-label="Sethu privacy policy">
        <div className="container page-layout">
          <PageToc headings={headings} />

          <div className="page-main">
            <div className="policy-meta glass-panel">
              <div className="policy-meta-row">
                <span className="policy-meta-label">Applies to</span>
                <span className="policy-meta-value">{appliesTo}</span>
              </div>
              <div className="policy-meta-row">
                <span className="policy-meta-label">Contact</span>
                <span className="policy-meta-value">
                  <a className="text-link-inline" href="https://github.com/maker224/sethu/issues" target="_blank" rel="noopener noreferrer">
                    github.com/maker224/sethu/issues
                  </a>
                </span>
              </div>
            </div>

            <article className="prose glass-panel">
              <ReactMarkdown remarkPlugins={[remarkGfm]} components={markdownComponents}>
                {body}
              </ReactMarkdown>
            </article>

            <div className="legal-foot glass-panel">
              <div>
                <strong>Your data never leaves your devices.</strong>
                <p>Questions about this policy or a permission? Open an issue on GitHub — we answer in public.</p>
              </div>
              <a
                className="button button-soft button-small"
                href="https://github.com/maker224/sethu/issues"
                target="_blank"
                rel="noopener noreferrer"
              >
                Ask a question
                <ArrowUpRightIcon size={14} />
              </a>
            </div>
          </div>
        </div>
      </section>
    </>
  );
}
