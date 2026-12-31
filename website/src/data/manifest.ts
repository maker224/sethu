export type PlatformKey = 'macos' | 'windows' | 'android';

export type ArtifactKey =
  | 'dmg'
  | 'zip'
  | 'setupExe'
  | 'msi'
  | 'previewExe'
  | 'apk'
  | 'aab'
  | (string & {});

export interface ManifestArtifact {
  name: string;
  file: string;
  url: string;
  sha256: string;
  size: number;
}

export type PlatformArtifacts = Partial<Record<ArtifactKey, ManifestArtifact>> & {
  [key: string]: ManifestArtifact | undefined;
};

export interface ReleaseManifest {
  schemaVersion: number;
  version: string;
  build?: number;
  androidVersionCode?: number;
  tag?: string;
  releaseDate: string;
  publishedAt?: string;
  notesUrl?: string;
  source?: string;
  changelog?: string[];
  artifacts: {
    macos?: PlatformArtifacts;
    windows?: PlatformArtifacts;
    android?: PlatformArtifacts;
    [key: string]: PlatformArtifacts | undefined;
  };
}

export const PLATFORMS: PlatformKey[] = ['macos', 'windows', 'android'];

export const PLATFORM_META: Record<
  PlatformKey,
  {
    name: string;
    requirement: string;
    detail: string;
    downloadVerb: string;
    extension: string;
  }
> = {
  macos: {
    name: 'macOS',
    requirement: 'macOS 14+',
    detail: 'Universal · Apple silicon & Intel',
    downloadVerb: 'Download for macOS',
    extension: '.dmg',
  },
  windows: {
    name: 'Windows',
    requirement: 'Windows 10 / 11',
    detail: '64-bit · per-user install or portable',
    downloadVerb: 'Download for Windows',
    extension: '.exe',
  },
  android: {
    name: 'Android',
    requirement: 'Android 8.0+',
    detail: 'Direct APK · Google Play',
    downloadVerb: 'Download for Android',
    extension: '.apk',
  },
};

export const ARTIFACT_ORDER: Record<PlatformKey, string[]> = {
  macos: ['dmg', 'zip'],
  windows: ['setupExe', 'msi', 'previewExe'],
  android: ['apk', 'aab'],
};

export const ARTIFACT_LABELS: Record<string, string> = {
  dmg: 'DMG installer',
  zip: 'Updater ZIP',
  setupExe: 'Setup EXE',
  msi: 'MSI installer',
  previewExe: 'Portable preview',
  apk: 'Android APK',
  aab: 'Play App Bundle',
};

export const ARTIFACT_BUTTON_LABELS: Record<string, string> = {
  dmg: 'Download .dmg',
  zip: 'Download .zip',
  setupExe: 'Download Setup .exe',
  msi: 'Download .msi',
  previewExe: 'Portable .exe',
  apk: 'Download .apk',
  aab: 'Download .aab',
};

export function isPlatformKey(value: string): value is PlatformKey {
  return value === 'macos' || value === 'windows' || value === 'android';
}

export function isSha256(value: unknown): value is string {
  return typeof value === 'string' && /^[a-f0-9]{64}$/i.test(value);
}

function normalizeArtifact(raw: unknown): ManifestArtifact | null {
  if (!raw || typeof raw !== 'object') return null;
  const record = raw as Record<string, unknown>;
  const name = typeof record.name === 'string' ? record.name : typeof record.file === 'string' ? record.file : '';
  const url = typeof record.url === 'string' ? record.url : '';
  const size = Number(record.size);
  if (!name || !/^https?:\/\//i.test(url) || !isSha256(record.sha256) || !Number.isFinite(size) || size < 0) {
    return null;
  }
  return {
    name,
    file: typeof record.file === 'string' ? record.file : name,
    url,
    sha256: record.sha256.toLowerCase(),
    size,
  };
}

export function normalizeManifest(raw: unknown): ReleaseManifest | null {
  if (!raw || typeof raw !== 'object') return null;
  const record = raw as Record<string, unknown>;
  if (typeof record.version !== 'string' || !/^\d+\.\d+\.\d+/.test(record.version)) return null;
  if (!record.artifacts || typeof record.artifacts !== 'object') return null;

  const artifacts: ReleaseManifest['artifacts'] = {};
  for (const [platform, group] of Object.entries(record.artifacts as Record<string, unknown>)) {
    if (!isPlatformKey(platform) || !group || typeof group !== 'object') continue;
    const normalized: PlatformArtifacts = {};
    for (const [key, value] of Object.entries(group as Record<string, unknown>)) {
      const artifact = normalizeArtifact(value);
      if (artifact) normalized[key] = artifact;
    }
    if (Object.keys(normalized).length > 0) artifacts[platform] = normalized;
  }
  if (Object.keys(artifacts).length === 0) return null;

  const releaseDate =
    typeof record.releaseDate === 'string' && /^\d{4}-\d{2}-\d{2}/.test(record.releaseDate)
      ? record.releaseDate
      : typeof record.publishedAt === 'string' && /^\d{4}-\d{2}-\d{2}/.test(record.publishedAt)
        ? record.publishedAt.slice(0, 10)
        : new Date().toISOString().slice(0, 10);

  return {
    schemaVersion: typeof record.schemaVersion === 'number' ? record.schemaVersion : 1,
    version: record.version,
    ...(Number.isFinite(Number(record.build)) && Number(record.build) > 0 ? { build: Number(record.build) } : {}),
    ...(Number.isFinite(Number(record.androidVersionCode)) && Number(record.androidVersionCode) > 0
      ? { androidVersionCode: Number(record.androidVersionCode) }
      : {}),
    ...(typeof record.tag === 'string' ? { tag: record.tag } : {}),
    releaseDate,
    ...(typeof record.publishedAt === 'string' ? { publishedAt: record.publishedAt } : {}),
    ...(typeof record.notesUrl === 'string' && /^https:\/\//.test(record.notesUrl) ? { notesUrl: record.notesUrl } : {}),
    ...(typeof record.source === 'string' ? { source: record.source } : {}),
    ...(Array.isArray(record.changelog)
      ? { changelog: record.changelog.filter((item): item is string => typeof item === 'string').slice(0, 12) }
      : {}),
    artifacts,
  };
}

export interface OrderedArtifact {
  key: string;
  artifact: ManifestArtifact;
  label: string;
}

export function platformArtifacts(manifest: ReleaseManifest, platform: PlatformKey): OrderedArtifact[] {
  const group = manifest.artifacts[platform];
  if (!group) return [];
  const seen = new Set<string>();
  const ordered: OrderedArtifact[] = [];
  for (const key of ARTIFACT_ORDER[platform]) {
    const artifact = group[key];
    if (artifact) {
      ordered.push({ key, artifact, label: ARTIFACT_LABELS[key] || key });
      seen.add(key);
    }
  }
  for (const [key, artifact] of Object.entries(group)) {
    if (!artifact || seen.has(key)) continue;
    ordered.push({ key, artifact, label: ARTIFACT_LABELS[key] || key });
  }
  return ordered;
}

export function primaryArtifact(manifest: ReleaseManifest, platform: PlatformKey): OrderedArtifact | null {
  return platformArtifacts(manifest, platform)[0] || null;
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) return '—';
  if (bytes >= 1024 ** 3) return `${(bytes / 1024 ** 3).toFixed(2)} GB`;
  if (bytes >= 1024 ** 2) {
    const value = bytes / 1024 ** 2;
    return `${value >= 100 ? value.toFixed(0) : value.toFixed(1)} MB`;
  }
  if (bytes >= 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${bytes} B`;
}

export function formatReleaseDate(date: string): string {
  const parsed = new Date(`${date}T00:00:00Z`);
  if (Number.isNaN(parsed.getTime())) return date;
  return new Intl.DateTimeFormat('en-US', {
    month: 'long',
    day: 'numeric',
    year: 'numeric',
    timeZone: 'UTC',
  }).format(parsed);
}

export function shortHash(hash: string, head = 8, tail = 6): string {
  if (hash.length <= head + tail + 1) return hash;
  return `${hash.slice(0, head)}…${hash.slice(-tail)}`;
}

export function artifactDownloadLabel(platform: PlatformKey, key: string): string {
  return ARTIFACT_BUTTON_LABELS[key] || `Download ${PLATFORM_META[platform].extension}`;
}
