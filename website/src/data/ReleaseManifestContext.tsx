import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import bundledRaw from '../../release-manifest.json';
import { normalizeManifest, type ReleaseManifest } from './manifest';

const parsedBundled = normalizeManifest(bundledRaw);
if (!parsedBundled) {
  throw new Error('Bundled release-manifest.json is invalid.');
}
const bundledManifest: ReleaseManifest = parsedBundled;

interface ReleaseManifestValue {
  manifest: ReleaseManifest;
  source: 'bundled' | 'live';
}

const ReleaseManifestContext = createContext<ReleaseManifestValue>({
  manifest: bundledManifest,
  source: 'bundled',
});

export function ReleaseManifestProvider({ children }: { children: ReactNode }) {
  const [manifest, setManifest] = useState<ReleaseManifest>(bundledManifest);
  const [source, setSource] = useState<'bundled' | 'live'>('bundled');

  useEffect(() => {
    const controller = new AbortController();
    const url = `${import.meta.env.BASE_URL}release-manifest.json`;
    fetch(url, { cache: 'no-store', headers: { Accept: 'application/json' }, signal: controller.signal })
      .then((response) => (response.ok ? response.json() : Promise.reject(new Error(`HTTP ${response.status}`))))
      .then((payload: unknown) => {
        const next = normalizeManifest(payload);
        if (next) {
          setManifest(next);
          setSource('live');
        }
      })
      .catch(() => {
        /* Keep the bundled manifest when offline or when the sync file is missing. */
      });
    return () => controller.abort();
  }, []);

  const value = useMemo(() => ({ manifest, source }), [manifest, source]);
  return <ReleaseManifestContext.Provider value={value}>{children}</ReleaseManifestContext.Provider>;
}

export function useReleaseManifest(): ReleaseManifestValue {
  return useContext(ReleaseManifestContext);
}
