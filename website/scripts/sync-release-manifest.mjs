#!/usr/bin/env node
/**
 * Syncs the latest stable GitHub Release into website/release-manifest.json.
 *
 * Resolution order for the newest stable `vX.Y.Z` release:
 *   1. A `release-manifest.json` asset attached to the release.
 *   2. A manifest assembled from the release's SHA256SUMS*.txt + asset list
 *      (used for releases published before the manifest pipeline existed).
 *
 * If the network/API is unavailable the script exits 0 and leaves the bundled
 * release-manifest.json in place so static builds never fail because of GitHub.
 */
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import process from 'node:process';

const REPO = process.env.GITHUB_REPOSITORY || 'maker224/sethu';
const OUTPUT = path.resolve(process.cwd(), 'release-manifest.json');
const TOKEN = process.env.GITHUB_TOKEN || '';
const API = `https://api.github.com/repos/${REPO}`;

const HEADERS = {
  Accept: 'application/vnd.github+json',
  'User-Agent': 'sethu-website-manifest-sync',
  'X-GitHub-Api-Version': '2022-11-28',
  ...(TOKEN ? { Authorization: `Bearer ${TOKEN}` } : {}),
};

function log(message) {
  console.log(`[release-manifest] ${message}`);
}

async function fetchText(url) {
  const response = await fetch(url, { headers: HEADERS, signal: AbortSignal.timeout(20_000) });
  if (!response.ok) throw new Error(`HTTP ${response.status} for ${url}`);
  return response.text();
}

async function fetchJson(url) {
  return JSON.parse(await fetchText(url));
}

function parseSemver(tag) {
  const match = /^v(\d+)\.(\d+)\.(\d+)$/.exec(tag || '');
  if (!match) return null;
  return match.slice(1).map(Number);
}

function compareSemverDesc(a, b) {
  const left = parseSemver(a.tag_name) || [0, 0, 0];
  const right = parseSemver(b.tag_name) || [0, 0, 0];
  for (let index = 0; index < 3; index += 1) {
    if (left[index] !== right[index]) return right[index] - left[index];
  }
  return new Date(b.published_at || 0).getTime() - new Date(a.published_at || 0).getTime();
}

function sha256From(value) {
  return /^[a-f0-9]{64}$/i.test(value || '') ? value.toLowerCase() : null;
}

function isValidManifest(value) {
  if (!value || typeof value !== 'object') return false;
  if (typeof value.version !== 'string' || !value.version) return false;
  if (!value.artifacts || typeof value.artifacts !== 'object') return false;
  const entries = Object.values(value.artifacts).flatMap((group) =>
    group && typeof group === 'object' ? Object.values(group) : [],
  );
  if (entries.length === 0) return false;
  return entries.every(
    (artifact) =>
      artifact &&
      typeof artifact.name === 'string' &&
      typeof artifact.url === 'string' &&
      /^https:\/\//.test(artifact.url) &&
      sha256From(artifact.sha256) &&
      Number.isFinite(Number(artifact.size)),
  );
}

function classifyAsset(name) {
  const lower = name.toLowerCase();
  if (lower.endsWith('.msi')) return ['windows', 'msi'];
  if (lower.endsWith('.exe')) {
    if (lower.includes('preview')) return ['windows', 'previewExe'];
    return ['windows', 'setupExe'];
  }
  if (lower.endsWith('.dmg')) return ['macos', 'dmg'];
  if (lower.endsWith('.zip')) return ['macos', 'zip'];
  if (lower.endsWith('.apk')) return ['android', 'apk'];
  if (lower.endsWith('.aab')) return ['android', 'aab'];
  return null;
}

function parseChecksums(text) {
  const digests = new Map();
  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const match = /^([a-f0-9]{64})\s+\*?(.+)$/i.exec(line);
    if (match) digests.set(match[2].trim(), match[1].toLowerCase());
  }
  return digests;
}

function extractHighlights(body) {
  const highlights = [];
  for (const rawLine of (body || '').split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line.startsWith('- ') && !line.startsWith('* ')) continue;
    const text = line
      .slice(2)
      .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
      .replace(/[*_`]/g, '')
      .replace(/\s+/g, ' ')
      .trim();
    if (text.length >= 12 && !highlights.includes(text)) highlights.push(text);
    if (highlights.length >= 6) break;
  }
  return highlights;
}

function releaseDateOf(release) {
  const source = release.published_at || release.created_at || new Date().toISOString();
  return new Date(source).toISOString().slice(0, 10);
}

async function manifestFromReleaseAsset(release, asset) {
  const data = JSON.parse(await fetchText(asset.browser_download_url));
  if (!isValidManifest(data)) throw new Error('asset manifest failed validation');
  const artifacts = {};
  for (const [platform, group] of Object.entries(data.artifacts)) {
    if (!group || typeof group !== 'object') continue;
    artifacts[platform] = {};
    for (const [key, artifact] of Object.entries(group)) {
      artifacts[platform][key] = {
        name: artifact.name,
        file: artifact.file || artifact.name,
        url: artifact.url,
        sha256: artifact.sha256.toLowerCase(),
        size: Number(artifact.size),
      };
    }
  }
  const text = (release.body || '').match(/\bbuild\s+(\d+)\b/i);
  const versionCode = (release.body || '').match(/\bversionCode\s+(\d+)\b/i);
  return {
    schemaVersion: 1,
    version: data.version || release.tag_name.replace(/^v/, ''),
    ...(Number.isFinite(Number(data.build)) && Number(data.build) > 0
      ? { build: Number(data.build) }
      : text
        ? { build: Number(text[1]) }
        : {}),
    ...(Number.isFinite(Number(data.androidVersionCode)) && Number(data.androidVersionCode) > 0
      ? { androidVersionCode: Number(data.androidVersionCode) }
      : versionCode
        ? { androidVersionCode: Number(versionCode[1]) }
        : {}),
    tag: release.tag_name,
    releaseDate: data.releaseDate || releaseDateOf(release),
    publishedAt: release.published_at || undefined,
    notesUrl: release.html_url || undefined,
    source: 'github-release-manifest',
    changelog: Array.isArray(data.changelog) ? data.changelog.slice(0, 12) : extractHighlights(release.body),
    artifacts,
  };
}

async function manifestFromChecksums(release) {
  const checksumAssets = release.assets.filter((asset) => /^SHA256SUMS.*\.txt$/i.test(asset.name));
  if (checksumAssets.length === 0) return null;
  const digests = new Map();
  for (const checksumAsset of checksumAssets) {
    const parsed = parseChecksums(await fetchText(checksumAsset.browser_download_url));
    for (const [name, digest] of parsed) digests.set(name, digest);
  }
  const artifacts = {};
  for (const asset of release.assets) {
    if (/^SHA256SUMS/i.test(asset.name) || asset.name === 'release-manifest.json') continue;
    const classified = classifyAsset(asset.name);
    const digest = sha256From(digests.get(asset.name));
    if (!classified || !digest) continue;
    const [platform, key] = classified;
    if (!artifacts[platform]) artifacts[platform] = {};
    if (artifacts[platform][key]) continue;
    artifacts[platform][key] = {
      name: asset.name,
      file: asset.name,
      url: asset.browser_download_url,
      sha256: digest,
      size: Number(asset.size),
    };
  }
  const artifactCount = Object.values(artifacts).reduce((total, group) => total + Object.keys(group).length, 0);
  if (artifactCount === 0) return null;
  const body = release.body || '';
  const build = body.match(/\bbuild\s+(\d+)\b/i);
  const versionCode = body.match(/\bversionCode\s+(\d+)\b/i);
  return {
    schemaVersion: 1,
    version: release.tag_name.replace(/^v/, ''),
    ...(build ? { build: Number(build[1]) } : {}),
    ...(versionCode
      ? { androidVersionCode: Number(versionCode[1]) }
      : build
        ? { androidVersionCode: Number(build[1]) }
        : {}),
    tag: release.tag_name,
    releaseDate: releaseDateOf(release),
    publishedAt: release.published_at || undefined,
    notesUrl: release.html_url || undefined,
    source: 'github-release-checksums',
    changelog: extractHighlights(body),
    artifacts,
  };
}

function describe(manifest) {
  const parts = [];
  for (const [platform, group] of Object.entries(manifest.artifacts)) {
    parts.push(`${platform}: ${Object.keys(group).join(', ')}`);
  }
  return parts.join(' | ');
}

async function main() {
  let existing = null;
  try {
    existing = JSON.parse(await readFile(OUTPUT, 'utf8'));
  } catch {
    existing = null;
  }

  let releases;
  try {
    releases = await fetchJson(`${API}/releases?per_page=50`);
  } catch (error) {
    log(`GitHub API unavailable (${error.message}); keeping bundled manifest${existing ? ` v${existing.version}` : ''}.`);
    return;
  }

  const stable = (Array.isArray(releases) ? releases : [])
    .filter((release) => !release.draft && !release.prerelease && parseSemver(release.tag_name) && Array.isArray(release.assets))
    .sort(compareSemverDesc);

  for (const release of stable) {
    const manifestAsset = release.assets.find((asset) => asset.name === 'release-manifest.json');
    if (manifestAsset) {
      try {
        const manifest = await manifestFromReleaseAsset(release, manifestAsset);
        await write(out(manifest));
        return;
      } catch (error) {
        log(`${release.tag_name}: release-manifest.json unusable (${error.message}); trying checksums.`);
      }
    }
    try {
      const manifest = await manifestFromChecksums(release);
      if (manifest) {
        await write(out(manifest));
        return;
      }
    } catch (error) {
      log(`${release.tag_name}: checksum fallback failed (${error.message}).`);
    }
  }

  log(`No usable stable release found; keeping bundled manifest${existing ? ` v${existing.version}` : ''}.`);
}

function out(manifest) {
  return `${JSON.stringify(manifest, null, 2)}\n`;
}

async function write(content) {
  const manifest = JSON.parse(content);
  await writeFile(OUTPUT, content, 'utf8');
  log(`synced v${manifest.version} from ${manifest.source} (${describe(manifest)}) -> ${path.relative(process.cwd(), OUTPUT)}`);
}

main().catch((error) => {
  console.warn(`[release-manifest] sync skipped: ${error.message}`);
  process.exitCode = 0;
});
