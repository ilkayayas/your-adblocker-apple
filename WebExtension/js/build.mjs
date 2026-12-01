// Bundles the web extension into ../Resources, which the Xcode target copies
// into the app extension. Run through scripts/build-webext.sh.
import { build } from 'esbuild';
import { cp, mkdir, rm } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = dirname(fileURLToPath(import.meta.url));
const out = join(root, '..', 'Resources');

await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });

await build({
    entryPoints: {
        background: join(root, 'src/background.js'),
        content: join(root, 'src/content.js'),
        popup: join(root, 'src/popup/popup.js'),
    },
    outdir: out,
    bundle: true,
    format: 'iife',
    target: 'safari17',
    // Readable output: Safari extensions are reviewed, and this is GPL code.
    minify: false,
    legalComments: 'inline',
    logLevel: 'info',
});

await cp(join(root, 'static'), out, { recursive: true });
await cp(join(root, 'src/popup/popup.html'), join(out, 'popup.html'));
await cp(join(root, 'src/popup/popup.css'), join(out, 'popup.css'));
