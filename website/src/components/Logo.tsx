import { useId } from 'react';

export function SethuMark({ size = 36, className }: { size?: number; className?: string }) {
  const uid = useId().replace(/[^a-zA-Z0-9_-]/g, '');
  const bgId = `sethu-bg-${uid}`;
  const glowId = `sethu-glow-${uid}`;
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      width={size}
      height={size}
      viewBox="0 0 64 64"
      className={className}
      aria-hidden="true"
      focusable="false"
    >
      <defs>
        <linearGradient id={bgId} x1="8" y1="4" x2="56" y2="62" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#58D3FF" />
          <stop offset="0.5" stopColor="#2F7CF6" />
          <stop offset="1" stopColor="#1B49CC" />
        </linearGradient>
        <radialGradient id={glowId} cx="0" cy="0" r="1" gradientTransform="translate(18 8) rotate(52) scale(58)">
          <stop offset="0" stopColor="#fff" stopOpacity="0.42" />
          <stop offset="0.62" stopColor="#fff" stopOpacity="0" />
        </radialGradient>
      </defs>
      <rect x="2" y="2" width="60" height="60" rx="17" fill={`url(#${bgId})`} />
      <rect x="2" y="2" width="60" height="60" rx="17" fill={`url(#${glowId})`} />
      <rect x="3" y="3" width="58" height="58" rx="16" fill="none" stroke="#fff" strokeOpacity="0.24" strokeWidth="1.5" />
      <g fill="none" stroke="#fff" strokeLinecap="round">
        <path d="M15 28.5a18 18 0 0 1 34 0" strokeWidth="3.8" />
        <path d="M20.4 31.6a11.9 11.9 0 0 1 23.2 0" strokeWidth="3.8" />
        <path d="M25.8 34.5a5.8 5.8 0 0 1 12.4 0" strokeWidth="3.8" />
      </g>
      <circle cx="32" cy="37" r="3.4" fill="#fff" />
      <rect x="24.5" y="42.5" width="15" height="16.5" rx="3.2" fill="none" stroke="#fff" strokeWidth="3" />
      <path d="M29.5 47h5" stroke="#fff" strokeWidth="2.2" strokeLinecap="round" />
    </svg>
  );
}

export function Brand({ compact = false }: { compact?: boolean }) {
  return (
    <span className="brand">
      <SethuMark size={36} className="brand-mark" />
      <span className="brand-text">
        <span className="brand-name">Sethu</span>
        {!compact ? <span className="brand-sub">sethu.v1</span> : null}
      </span>
    </span>
  );
}
