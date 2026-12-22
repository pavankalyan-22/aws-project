import { cp, mkdir, readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';

const root = resolve(import.meta.dirname, '..');
const source = resolve(root, 'src');
const output = resolve(root, 'dist');
const version = process.env.APP_VERSION || 'local';

if (!/^[a-zA-Z0-9._-]{1,64}$/.test(version)) {
  throw new Error('APP_VERSION must be 1–64 letters, digits, dots, underscores, or dashes');
}

await mkdir(output, { recursive: true });
await cp(source, output, { recursive: true });
const html = await readFile(resolve(output, 'index.html'), 'utf8');
await writeFile(resolve(output, 'index.html'), html.replaceAll('__BUILD_VERSION__', version));
await writeFile(resolve(output, 'version.json'), `${JSON.stringify({ version })}\n`);
console.log(`Built static site: ${version}`);
