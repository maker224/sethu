import type { ReactNode } from 'react';

export interface IconProps {
  size?: number;
  className?: string;
  title?: string;
}

type StrokeIconProps = IconProps & {
  children: ReactNode;
  viewBox?: string;
};

function StrokeIcon({ children, size = 18, className, title, viewBox = '0 0 24 24' }: StrokeIconProps) {
  const labelled = Boolean(title);
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      width={size}
      height={size}
      viewBox={viewBox}
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      aria-hidden={labelled ? undefined : true}
      role={labelled ? 'img' : undefined}
      focusable="false"
    >
      {labelled ? <title>{title}</title> : null}
      {children}
    </svg>
  );
}

function FillIcon({
  d,
  size = 18,
  className,
  title,
  viewBox = '0 0 24 24',
}: IconProps & { d: string; viewBox?: string }) {
  const labelled = Boolean(title);
  return (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      width={size}
      height={size}
      viewBox={viewBox}
      fill="currentColor"
      className={className}
      aria-hidden={labelled ? undefined : true}
      role={labelled ? 'img' : undefined}
      focusable="false"
    >
      {labelled ? <title>{title}</title> : null}
      <path d={d} />
    </svg>
  );
}

export function AppleIcon(props: IconProps) {
  return (
    <FillIcon
      {...props}
      d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"
    />
  );
}

export function WindowsIcon(props: IconProps) {
  return (
    <FillIcon
      {...props}
      d="M3 4.7 10.6 3.6v7.9H3V4.7Zm8.8-1.3L21 2v9.5h-9.2V3.4ZM3 12.5h7.6v7.9L3 19.3v-6.8Zm8.8 0H21V22l-9.2-1.3v-8.2Z"
    />
  );
}

export function AndroidIcon(props: IconProps) {
  return (
    <FillIcon
      {...props}
      d="M8.2 5.5 7 3.6a.5.5 0 0 1 .85-.52l1.26 1.98A8.7 8.7 0 0 1 12 4.6c.66 0 1.3.12 1.89.36l1.26-1.88a.5.5 0 0 1 .85.52L14.8 5.5A7.7 7.7 0 0 1 20 12H4a7.7 7.7 0 0 1 4.2-6.5Zm-.7 3.15a.85.85 0 1 0 0 1.7.85.85 0 0 0 0-1.7Zm9 0a.85.85 0 1 0 0 1.7.85.85 0 0 0 0-1.7ZM4.4 13h15.2v5.6a2 2 0 0 1-2 2h-1.2v1.6a1.15 1.15 0 0 1-2.3 0V20.6h-2.2v1.6a1.15 1.15 0 0 1-2.3 0V20.6H6.4a2 2 0 0 1-2-2V13Z"
    />
  );
}

export function GitHubIcon(props: IconProps) {
  return (
    <FillIcon
      {...props}
      d="M12 .3C5.37.3 0 5.67 0 12.3c0 5.3 3.44 9.8 8.2 11.39.6.11.82-.26.82-.58 0-.28-.01-1.04-.02-2.04-3.34.72-4.04-1.61-4.04-1.61C4.42 18.37 3.63 18 3.63 18c-1.09-.74.08-.73.08-.73 1.2.09 1.84 1.24 1.84 1.24 1.07 1.83 2.81 1.3 3.5 1 .1-.78.42-1.31.76-1.61-2.67-.3-5.47-1.33-5.47-5.93 0-1.31.47-2.38 1.24-3.22-.13-.3-.54-1.52.1-3.18 0 0 1.01-.32 3.3 1.23a11.5 11.5 0 0 1 6 0c2.28-1.55 3.29-1.23 3.29-1.23.65 1.66.24 2.88.12 3.18.77.84 1.23 1.91 1.23 3.22 0 4.61-2.81 5.62-5.48 5.92.42.37.81 1.1.81 2.22 0 1.61-.02 2.9-.02 3.29 0 .32.22.7.83.58A12 12 0 0 0 24 12.3C24 5.67 18.63.3 12 .3Z"
    />
  );
}

export function ArrowRightIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M5 12h14M13 6l6 6-6 6" />
    </StrokeIcon>
  );
}

export function ArrowUpRightIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M7 17 17 7M8 7h9v9" />
    </StrokeIcon>
  );
}

export function ArrowDownIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M12 4v15M6 13l6 6 6-6" />
    </StrokeIcon>
  );
}

export function DownloadIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M12 3v12M7.5 10.5 12 15l4.5-4.5M4 19.5h16" />
    </StrokeIcon>
  );
}

export function CheckIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="m4.5 12.5 4.6 4.6L19.5 6.8" />
    </StrokeIcon>
  );
}

export function CopyIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="8.5" y="8.5" width="11" height="11" rx="2.2" />
      <path d="M15.5 8.5V6.8a2 2 0 0 0-2-2H6.8a2 2 0 0 0-2 2v6.7a2 2 0 0 0 2 2h1.7" />
    </StrokeIcon>
  );
}

export function LockIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="4.5" y="10.5" width="15" height="10" rx="2.4" />
      <path d="M8 10.5V7.8a4 4 0 0 1 8 0v2.7M12 14.5v2.4" />
    </StrokeIcon>
  );
}

export function WifiIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M3.5 9.2a12.2 12.2 0 0 1 17 0M6.6 12.5a7.7 7.7 0 0 1 10.8 0M9.7 15.8a3.3 3.3 0 0 1 4.6 0" />
      <circle cx="12" cy="19" r="1" fill="currentColor" stroke="none" />
    </StrokeIcon>
  );
}

export function ShieldIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M12 3 5 5.7v5.6c0 4.3 2.8 7.8 7 9.7 4.2-1.9 7-5.4 7-9.7V5.7L12 3Z" />
      <path d="m9 12.2 2.1 2.1 4-4.3" />
    </StrokeIcon>
  );
}

export function KeyIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <circle cx="8" cy="15.5" r="3.8" />
      <path d="m10.8 12.8 8.7-8.7M16 7.6l2.4 2.4M13.4 10.2l2 2" />
    </StrokeIcon>
  );
}

export function FileTextIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M6.5 3.5h7.2l4.3 4.3v11.7a1.5 1.5 0 0 1-1.5 1.5H6.5A1.5 1.5 0 0 1 5 19.5V5a1.5 1.5 0 0 1 1.5-1.5Z" />
      <path d="M13.5 3.5V8H18M8.5 12h7M8.5 15.5h7" />
    </StrokeIcon>
  );
}

export function ClipboardIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="5" y="5" width="14" height="16" rx="2.3" />
      <path d="M9 5V4.3A1.8 1.8 0 0 1 10.8 2.5h2.4A1.8 1.8 0 0 1 15 4.3V5M8.5 10.5h7M8.5 14.5h7M8.5 18h4" />
    </StrokeIcon>
  );
}

export function QrCodeIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="3.5" y="3.5" width="6.5" height="6.5" rx="1.2" />
      <rect x="14" y="3.5" width="6.5" height="6.5" rx="1.2" />
      <rect x="3.5" y="14" width="6.5" height="6.5" rx="1.2" />
      <path d="M14 14h2.8v2.8H14zM17.7 17.7h2.8v2.8h-2.8zM14 20.5h1.6M20.5 14v1.6" />
    </StrokeIcon>
  );
}

export function CursorClickIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="m6 4.5 11.3 6.7-5 1.6-2.2 4.9L6 4.5Z" />
      <path d="M4 3.5 3 2M8.2 3.2l.5-1.6M4.8 8.2l-1.6.5" />
    </StrokeIcon>
  );
}

export function TerminalIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="3" y="4.5" width="18" height="15" rx="2.5" />
      <path d="m7.3 9.5 3 2.7-3 2.7M12.7 15.2h4" />
    </StrokeIcon>
  );
}

export function CameraIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M4 7.5h3l1.4-2h7.2l1.4 2h3A1.5 1.5 0 0 1 21.5 9v8.5a1.5 1.5 0 0 1-1.5 1.5H4a1.5 1.5 0 0 1-1.5-1.5V9A1.5 1.5 0 0 1 4 7.5Z" />
      <circle cx="12" cy="13" r="3.7" />
    </StrokeIcon>
  );
}

export function ScanLineIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M4 8.5V5.8A1.8 1.8 0 0 1 5.8 4h2.7M15.5 4h2.7A1.8 1.8 0 0 1 20 5.8v2.7M20 15.5v2.7a1.8 1.8 0 0 1-1.8 1.8h-2.7M8.5 20H5.8A1.8 1.8 0 0 1 4 18.2v-2.7M3.5 12h17" />
    </StrokeIcon>
  );
}

export function MenuIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M4 7h16M4 12h16M4 17h16" />
    </StrokeIcon>
  );
}

export function CloseIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="m6 6 12 12M18 6 6 18" />
    </StrokeIcon>
  );
}

export function SparklesIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M12 3.5c.5 3.9 2.1 5.5 6 6-3.9.5-5.5 2.1-6 6-.5-3.9-2.1-5.5-6-6 3.9-.5 5.5-2.1 6-6ZM18.5 14.5c.25 1.9 1.1 2.75 3 3-1.9.25-2.75 1.1-3 3-.25-1.9-1.1-2.75-3-3 1.9-.25 2.75-1.1 3-3ZM5.5 15c.2 1.45.85 2.1 2.3 2.3-1.45.2-2.1.85-2.3 2.3-.2-1.45-.85-2.1-2.3-2.3 1.45-.2 2.1-.85 2.3-2.3Z" />
    </StrokeIcon>
  );
}

export function LinkIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M10 13.8a4.2 4.2 0 0 0 6 0l2.4-2.4a4.2 4.2 0 0 0-6-6l-1.4 1.4M14 10.2a4.2 4.2 0 0 0-6 0l-2.4 2.4a4.2 4.2 0 0 0 6 6l1.4-1.4" />
    </StrokeIcon>
  );
}

export function LayersIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="m12 3.5 8.5 4.6L12 12.7 3.5 8.1 12 3.5Z" />
      <path d="m4.3 12 7.7 4.2 7.7-4.2M4.3 15.8l7.7 4.2 7.7-4.2" />
    </StrokeIcon>
  );
}

export function BoltIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M13 2.8 4.8 13.5h6.1L10.8 21l8.4-10.9h-6.3L13 2.8Z" />
    </StrokeIcon>
  );
}

export function ChevronDownIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="m6 9 6 6 6-6" />
    </StrokeIcon>
  );
}

export function ExternalLinkIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M13.5 5H19v5.5M19 5l-7.5 7.5M17 13.8v4.7a1.5 1.5 0 0 1-1.5 1.5h-10A1.5 1.5 0 0 1 4 18.5v-10A1.5 1.5 0 0 1 5.5 7h4.7" />
    </StrokeIcon>
  );
}

export function InfoIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <circle cx="12" cy="12" r="9" />
      <path d="M12 11v5.5M12 7.6v.1" />
    </StrokeIcon>
  );
}

export function RouterIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="3.5" y="13" width="17" height="7" rx="2" />
      <path d="M7 16.5h.01M10 16.5h.01M15 16.5h2.5M12 13V9.5M8.7 6.2a4.7 4.7 0 0 1 6.6 0M6.2 3.7a8.2 8.2 0 0 1 11.6 0" />
    </StrokeIcon>
  );
}

export function PhoneIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="6.5" y="2.8" width="11" height="18.4" rx="2.6" />
      <path d="M10.3 5.3h3.4M11 18.2h2" />
    </StrokeIcon>
  );
}

export function MonitorIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="3" y="4" width="18" height="12.5" rx="2" />
      <path d="M9 20.5h6M12 16.5v4" />
    </StrokeIcon>
  );
}

export function VolumeIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M4 9.5h3.4l4-3.5v12l-4-3.5H4a1 1 0 0 1-1-1v-3a1 1 0 0 1 1-1ZM15 9a4.2 4.2 0 0 1 0 6M17.7 6.3a8 8 0 0 1 0 11.4" />
    </StrokeIcon>
  );
}

export function EyeIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M2.8 12s3.3-6 9.2-6 9.2 6 9.2 6-3.3 6-9.2 6-9.2-6-9.2-6Z" />
      <circle cx="12" cy="12" r="2.7" />
    </StrokeIcon>
  );
}

export function AlertIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M10.3 4.2 2.9 17a2 2 0 0 0 1.7 3h14.8a2 2 0 0 0 1.7-3L13.7 4.2a2 2 0 0 0-3.4 0Z" />
      <path d="M12 9v4.5M12 16.8v.1" />
    </StrokeIcon>
  );
}

export function RefreshIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="M20 7v5h-5M4 17v-5h5" />
      <path d="M6.2 7.2a7.5 7.5 0 0 1 12.4 2.5M17.8 16.8a7.5 7.5 0 0 1-12.4-2.5" />
    </StrokeIcon>
  );
}

export function ServerIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="4" y="4" width="16" height="6.5" rx="2" />
      <rect x="4" y="13.5" width="16" height="6.5" rx="2" />
      <path d="M7.5 7.2h.01M7.5 16.8h.01M12 7.2h4.5M12 16.8h4.5" />
    </StrokeIcon>
  );
}

export function GlobeIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <circle cx="12" cy="12" r="9" />
      <path d="M3.5 12h17M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18" />
    </StrokeIcon>
  );
}

export function MousePointerIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <path d="m5 3.8 13 7.6-5.8 1.8-2.5 5.6L5 3.8Z" />
    </StrokeIcon>
  );
}

export function CheckCircleIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <circle cx="12" cy="12" r="9" />
      <path d="m8.2 12.3 2.5 2.5 5.1-5.4" />
    </StrokeIcon>
  );
}

export function CalendarIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="3.5" y="5" width="17" height="15.5" rx="2.3" />
      <path d="M8 3v4M16 3v4M3.5 10h17" />
    </StrokeIcon>
  );
}

export function ToggleIcon(props: IconProps) {
  return (
    <StrokeIcon {...props}>
      <rect x="2.8" y="7" width="18.4" height="10" rx="5" />
      <circle cx="15.5" cy="12" r="2.6" fill="currentColor" stroke="none" />
    </StrokeIcon>
  );
}

export function PlayStoreGlyph({ size = 22 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" aria-hidden="true" focusable="false">
      <path d="M3.6 2.4c-.37.28-.6.74-.6 1.34v16.52c0 .6.23 1.06.6 1.34l.09.08 9.25-9.25v-.22L3.69 2.32l-.09.08Z" fill="#00D7FE" />
      <path d="m15.94 15.52-3-3v-.22l3-3 .07.04 3.56 2.02c1.02.58 1.02 1.52 0 2.1l-3.56 2.02-.07.04Z" fill="#FFCE00" />
      <path d="m16.01 15.48-3.07-3.07-9.34 9.34c.34.36.9.4 1.53.05l10.88-6.32Z" fill="#FF3A44" />
      <path d="M16.01 8.94 5.13 2.62c-.63-.36-1.19-.31-1.53.05l9.34 9.34 3.07-3.07Z" fill="#00F076" />
    </svg>
  );
}
