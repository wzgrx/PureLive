import { mkdir, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { DETAIL_URL, IMAGE_WIDTH, convertImage, originalName } from './lib.mjs';

const root = path.resolve(import.meta.dirname, '../../..');
const out = path.join(root, 'apps/pure_live/assets/emo/images/xiaohongshu');
const sources = path.join(import.meta.dirname, 'sources');
const tablePath = path.join(root, 'apps/pure_live/assets/emo/json/xiaohongshu.json');

async function fetchBytes(url) {
  const response = await fetch(url, {
    headers: { 'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/155.0.0.0 Safari/537.36' },
    redirect: 'follow',
  });
  if (!response.ok) throw new Error(`${response.status} ${url}`);
  return Buffer.from(await response.arrayBuffer());
}

const detail = await (await fetch(DETAIL_URL, { headers: { 'user-agent': 'Mozilla/5.0' }, redirect: 'follow' })).json();
if (!detail?.success || detail.code !== 0) throw new Error(`detail failed: ${detail?.code} ${detail?.msg}`);
const tabs = detail?.data?.emoji?.tabs ?? [];
const items = tabs.flatMap((tab) => (tab.collection ?? []).flatMap((collection) => collection.emoji ?? []));
if (!items.length) throw new Error('detail returned no emoji');

await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });

const entries = {};
const seen = new Map();
const failures = [];
for (const item of items) {
  const code = String(item.image_name ?? '').trim();
  const url = String(item.image ?? '').trim();
  if (!code || !url) {
    failures.push(`bad item ${JSON.stringify(item)}`);
    continue;
  }
  let name;
  try {
    name = originalName(url);
  } catch (error) {
    failures.push(`${code}: ${error.message}`);
    continue;
  }
  if (seen.has(name)) {
    entries[code] = { url: item.image, local_file: name };
    continue;
  }
  try {
    const result = await convertImage(await fetchBytes(url), name, out, sources);
    seen.set(name, result.frames);
    entries[code] = { url: item.image, local_file: result.localFile };
    const note = result.kind === 'gif-fallback' ? `, GIF kept (${result.reason})` : '';
    console.log(`${code} -> ${result.localFile} (${result.frames} frame${result.frames === 1 ? '' : 's'}, ${result.kind}${note})`);
  } catch (error) {
    failures.push(`${code}: ${error.message}`);
  }
}

await writeFile(tablePath, `${JSON.stringify(entries, null, 2)}\n`);
console.log(`${items.length} items, ${Object.keys(entries).length} codes, ${seen.size} pictures, ${failures.length} failed; width ${IMAGE_WIDTH}`);
for (const line of failures) console.error(`FAILED ${line}`);
process.exitCode = failures.length ? 1 : 0;
