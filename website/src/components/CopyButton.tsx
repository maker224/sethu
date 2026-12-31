import { useCopy } from '../hooks/useCopy';
import { CheckIcon, CopyIcon } from './Icons';

interface CopyButtonProps {
  value: string;
  label: string;
  copiedLabel?: string;
  className?: string;
  fullLabel?: boolean;
}

export function CopyButton({ value, label, copiedLabel = 'Copied', className = '', fullLabel = false }: CopyButtonProps) {
  const { copied, copy } = useCopy();
  return (
    <button
      type="button"
      className={`copy-button ${copied ? 'is-copied' : ''} ${className}`.trim()}
      onClick={() => {
        void copy(value);
      }}
      aria-label={copied ? `${label} — ${copiedLabel}` : label}
      title={label}
    >
      {copied ? <CheckIcon size={15} /> : <CopyIcon size={15} />}
      <span className={fullLabel ? '' : 'sr-only'}>{copied ? copiedLabel : 'Copy'}</span>
    </button>
  );
}
