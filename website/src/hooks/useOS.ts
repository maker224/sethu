import { useEffect, useState } from 'react';

export type OS = 'macos' | 'windows' | 'android' | 'other';

export function detectOS(): OS {
  if (typeof navigator === 'undefined') return 'other';
  const userAgent = navigator.userAgent || '';
  const platform = (navigator as Navigator & { userAgentData?: { platform?: string } }).userAgentData?.platform || navigator.platform || '';
  // iPadOS reports a Macintosh UA; treat touch-first Apple tablets as other.
  if (/Macintosh/i.test(userAgent) && (navigator.maxTouchPoints || 0) > 1) return 'other';
  if (/android/i.test(userAgent)) return 'android';
  if (/windows|win32|win64/i.test(userAgent) || /^win/i.test(platform)) return 'windows';
  if (/macintosh|mac os x|macppc|macintel/i.test(userAgent) || /^mac/i.test(platform)) return 'macos';
  return 'other';
}

export function useOS(): OS {
  const [os, setOS] = useState<OS>(() => detectOS());
  useEffect(() => {
    setOS(detectOS());
  }, []);
  return os;
}
