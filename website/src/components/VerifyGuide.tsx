import { useReleaseManifest } from '../data/ReleaseManifestContext';
import { primaryArtifact } from '../data/manifest';
import { CopyButton } from './CopyButton';
import { ShieldIcon } from './Icons';

export function VerifyGuide() {
  const { manifest } = useReleaseManifest();
  const mac = primaryArtifact(manifest, 'macos')?.artifact;
  const win = primaryArtifact(manifest, 'windows')?.artifact;
  const android = primaryArtifact(manifest, 'android')?.artifact;

  const macName = mac?.name || 'Sethu-<version>-universal.dmg';
  const winName = win?.name || 'Sethu-Setup-<version>-win-x64.exe';
  const unixCommand = `shasum -a 256 ${macName}\nshasum -a 256 ${android?.name || 'Sethu-<version>-android.apk'}`;
  const windowsCommand = `Get-FileHash .\\${winName} -Algorithm SHA256`;

  return (
    <div className="verify-card glass-panel">
      <div className="verify-head">
        <span className="verify-icon" aria-hidden="true">
          <ShieldIcon size={22} />
        </span>
        <div>
          <h3 className="verify-title">Verify every byte before you install.</h3>
          <p className="verify-lead">
            Each artifact’s SHA-256 and exact size live in{' '}
            <a href={`${import.meta.env.BASE_URL}release-manifest.json`} className="text-link-inline mono">
              release-manifest.json
            </a>
            . The macOS and Windows updaters fail closed if a single byte or the download size does not match.
          </p>
        </div>
      </div>

      <div className="verify-grid">
        <div className="code-card">
          <div className="code-card-head">
            <span className="code-card-title">macOS · Linux</span>
            <CopyButton value={unixCommand} label="Copy macOS verification command" fullLabel />
          </div>
          <pre className="code-block" tabIndex={0} aria-label="macOS and Linux checksum command">
            <code>
              <span className="code-dim">$</span> shasum -a 256 {macName}
              {'\n'}
              <span className="code-dim">$</span> shasum -a 256 {android?.name || 'Sethu-<version>-android.apk'}
            </code>
          </pre>
          <p className="code-hint">
            The output must match the SHA-256 shown beside each artifact above.
          </p>
        </div>

        <div className="code-card">
          <div className="code-card-head">
            <span className="code-card-title">Windows PowerShell</span>
            <CopyButton value={windowsCommand} label="Copy Windows verification command" fullLabel />
          </div>
          <pre className="code-block" tabIndex={0} aria-label="Windows PowerShell checksum command">
            <code>
              <span className="code-dim">&gt;</span> Get-FileHash .\{winName} -Algorithm SHA256
            </code>
          </pre>
          <p className="code-hint">
            Compare the <span className="mono">Hash</span> field with the Setup EXE SHA-256 above.
          </p>
        </div>
      </div>

      <div className="verify-foot">
        <span>
          Also published as <span className="mono">SHA256SUMS.txt</span> on each GitHub Release.
        </span>
        <a className="text-link" href="https://github.com/maker224/sethu/releases/latest" target="_blank" rel="noopener noreferrer">
          Open latest release
        </a>
      </div>
    </div>
  );
}
