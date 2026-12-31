import { useState } from 'react';
import { LockIcon, WifiIcon } from './Icons';

type ActionKey = 'otp' | 'file' | 'lock';

const ACTIONS: Array<{
  key: ActionKey;
  label: string;
  chip: string;
  message: string;
  phoneLabel: string;
  phoneValue: string;
  phoneSub: string;
}> = [
  {
    key: 'otp',
    label: 'Paste OTP',
    chip: 'sethu.otp',
    message: 'OTP 482 913 delivered to the HUD · clears in 60s',
    phoneLabel: 'OTP received',
    phoneValue: '482 913',
    phoneSub: 'clears in 60s',
  },
  {
    key: 'file',
    label: 'Drop a file',
    chip: 'sethu.vault.transfer',
    message: 'design-system.fig · 24.8 MB · checksum verified',
    phoneLabel: 'File received',
    phoneValue: 'design.fig',
    phoneSub: '24.8 MB · verified',
  },
  {
    key: 'lock',
    label: 'Step Away',
    chip: 'sethu.sentinel.lock.request',
    message: 'Phone locked remotely via Step Away',
    phoneLabel: 'Screen locked',
    phoneValue: 'Locked',
    phoneSub: 'via Step Away',
  },
];

const DEFAULT_COPY = {
  phoneLabel: 'Paired · Mac',
  phoneValue: 'Connected',
  phoneSub: 'pinned TLS 1.2',
};

export function BridgePreview() {
  const [active, setActive] = useState<ActionKey | null>(null);
  const [pulse, setPulse] = useState(0);

  const current = active ? ACTIONS.find((action) => action.key === active) || null : null;
  const phoneCopy = current
    ? { phoneLabel: current.phoneLabel, phoneValue: current.phoneValue, phoneSub: current.phoneSub }
    : DEFAULT_COPY;

  const trigger = (key: ActionKey) => {
    setActive(key);
    setPulse((value) => value + 1);
  };

  return (
    <div className="bridge-card glass-card" aria-label="Interactive Spatial Bridge preview">
      <div className="bridge-head">
        <div className="bridge-title">
          <span className="bridge-title-icon">
            <WifiIcon size={17} />
          </span>
          <span>
            <strong>Spatial Bridge</strong>
            <small>Live preview · your LAN</small>
          </span>
        </div>
        <span className="bridge-status">
          <span className="status-dot" aria-hidden="true" />
          Connected
        </span>
      </div>

      <div className="bridge-stage" data-action={active || 'idle'}>
        <div className="bridge-ambient" aria-hidden="true" />

        <div className="bridge-device bridge-laptop" aria-label="Mac or PC running Sethu">
          <div className="laptop-screen">
            <div className="laptop-bar">
              <span className="laptop-dots" aria-hidden="true">
                <i />
                <i />
                <i />
              </span>
              <span className="laptop-title">Sethu</span>
              <span className="laptop-live">
                <i aria-hidden="true" />
                live
              </span>
            </div>
            <div className="laptop-content">
              <div className="mini-panel mini-focus">
                <span className="mini-label">
                  <i className="mini-dot cyan" aria-hidden="true" />
                  Focus Feed
                </span>
                <span className="mini-line w70" />
                <span className="mini-line w48" />
              </div>
              <div className="mini-panel mini-clip">
                <span className="mini-label">
                  <i className="mini-dot violet" aria-hidden="true" />
                  Clipboard
                </span>
                <span className={`mini-otp tabular${active === 'otp' ? ' is-hot' : ''}`}>
                  {active === 'otp' ? '482 913' : '••• •••'}
                </span>
              </div>
              <div className={`mini-row${active === 'lock' ? ' is-hot' : ''}`}>
                <span>Step Away</span>
                <i className="mini-toggle" aria-hidden="true" />
              </div>
            </div>
          </div>
          <div className="laptop-base" aria-hidden="true">
            <span />
          </div>
        </div>

        <div className="bridge-link" aria-hidden="true">
          <span className="bridge-beam" />
          <span className="packet packet-a" />
          <span className="packet packet-b" />
          <span className="packet packet-c" />
          {pulse > 0 ? <span className="packet packet-burst" key={pulse} /> : null}
          <span className="bridge-core">
            <LockIcon size={12} />
            sethu.v1
          </span>
        </div>

        <div className="bridge-device bridge-phone" aria-label="Android phone paired with the desktop">
          <div className="phone-frame">
            <span className="phone-island" aria-hidden="true" />
            <div className="phone-screen">
              <div className="phone-top">
                <span>Sethu</span>
                <span className="phone-signal" aria-hidden="true">
                  <i />
                  <i />
                  <i />
                </span>
              </div>
              <div className={`phone-card${active ? ' is-hot' : ''}`}>
                <span className="phone-card-label">{phoneCopy.phoneLabel}</span>
                <strong className="tabular">{phoneCopy.phoneValue}</strong>
                <span className="phone-card-sub">{phoneCopy.phoneSub}</span>
              </div>
              <div className="phone-tiles" aria-hidden="true">
                <span>Drop</span>
                <span>Remote</span>
                <span>Focus</span>
                <span>Ring</span>
              </div>
            </div>
          </div>
        </div>

        <div className="bridge-telemetry glass-chip">
          <span className="telemetry-dot" aria-hidden="true" />
          <span className="tabular">2 ms latency</span>
          <span className="telemetry-sep" aria-hidden="true">
            •
          </span>
          <span>Pinned TLS 1.2</span>
        </div>
      </div>

      <div className="bridge-actions" role="group" aria-label="Preview a local continuity action">
        <span className="bridge-actions-label">Try it</span>
        {ACTIONS.map((action) => (
          <button
            key={action.key}
            type="button"
            className={`bridge-action${active === action.key ? ' is-active' : ''}`}
            onClick={() => trigger(action.key)}
          >
            {action.label}
          </button>
        ))}
      </div>

      <div className="bridge-log" aria-live="polite">
        <span className="bridge-log-tag">{current ? current.chip : 'sethu.v1'}</span>
        <span className="bridge-log-text">
          {current ? current.message : 'Device-to-device link ready. Nothing leaves your network.'}
        </span>
      </div>
    </div>
  );
}
