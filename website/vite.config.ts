import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { defineConfig, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';

const rootDir = path.dirname(fileURLToPath(import.meta.url));

function normalizeBase(raw: string | undefined): string {
  const trimmed = (raw || '/').replace(/^\/+|\/+$/g, '');
  return trimmed ? `/${trimmed}/` : '/';
}

const base = normalizeBase(process.env.VITE_BASE);
const siteUrl = (process.env.VITE_SITE_URL || 'https://maker224.github.io/sethu').replace(/\/+$/, '');
const manifestPath = path.resolve(rootDir, 'release-manifest.json');
const pageRoutes: Record<string, string> = {
  'index.html': '/',
  'privacy/index.html': '/privacy/',
  'docs/index.html': '/docs/',
  'downloads/index.html': '/downloads/',
};

function pageRouteFor(filename: string): string {
  const relative = path.relative(rootDir, filename).split(path.sep).join('/');
  return pageRoutes[relative] || '/';
}

function sethuSitePlugin(): Plugin {
  return {
    name: 'sethu-site',
    configureServer(server) {
      server.middlewares.use((request, response, next) => {
        const url = (request.url || '').split('?')[0];
        if (url === `${base}release-manifest.json` || url === '/release-manifest.json') {
          response.setHeader('Content-Type', 'application/json; charset=utf-8');
          response.setHeader('Cache-Control', 'no-store');
          response.end(fs.readFileSync(manifestPath));
          return;
        }
        next();
      });
    },
    transformIndexHtml: {
      order: 'pre',
      handler(html, context) {
        const route = pageRouteFor(context.filename);
        return html
          .replaceAll('__SITE_URL__', siteUrl)
          .replaceAll('__PAGE_URL__', `${siteUrl}${route}`)
          .replaceAll('__PAGE_PATH__', route);
      },
    },
    generateBundle() {
      this.emitFile({
        type: 'asset',
        fileName: 'release-manifest.json',
        source: fs.readFileSync(manifestPath),
      });
    },
    closeBundle() {
      const dist = path.resolve(rootDir, 'dist');
      const indexFile = path.join(dist, 'index.html');
      if (fs.existsSync(indexFile)) {
        fs.copyFileSync(indexFile, path.join(dist, '404.html'));
      }
    },
  };
}

export default defineConfig({
  base,
  plugins: [react(), sethuSitePlugin()],
  server: {
    fs: {
      allow: [rootDir, path.resolve(rootDir, '..')],
    },
  },
  preview: {
    port: 4173,
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    cssCodeSplit: true,
    rollupOptions: {
      input: {
        main: path.resolve(rootDir, 'index.html'),
        privacy: path.resolve(rootDir, 'privacy/index.html'),
        docs: path.resolve(rootDir, 'docs/index.html'),
        downloads: path.resolve(rootDir, 'downloads/index.html'),
      },
      output: {
        manualChunks(id) {
          if (id.includes('node_modules')) return 'vendor';
          return undefined;
        },
      },
    },
  },
});
