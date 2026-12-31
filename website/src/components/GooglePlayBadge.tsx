import { PlayStoreGlyph } from './Icons';

export function GooglePlayBadge() {
  return (
    <a
      className="play-badge"
      href="https://play.google.com/store/apps/details?id=com.maker224.sethu"
      target="_blank"
      rel="noopener noreferrer"
    >
      <PlayStoreGlyph size={25} />
      <span className="play-badge-text">
        <small>GET IT ON</small>
        <strong>Google Play</strong>
      </span>
      <span className="sr-only"> — Sethu</span>
    </a>
  );
}
