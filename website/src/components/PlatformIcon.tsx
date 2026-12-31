import type { PlatformKey } from '../data/manifest';
import { AndroidIcon, AppleIcon, WindowsIcon, type IconProps } from './Icons';

export function PlatformIcon({ platform, ...props }: { platform: PlatformKey } & IconProps) {
  if (platform === 'macos') return <AppleIcon {...props} />;
  if (platform === 'windows') return <WindowsIcon {...props} />;
  return <AndroidIcon {...props} />;
}
