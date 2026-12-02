import { mkdtemp, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import test from 'node:test';
import sharp from 'sharp';
import { convertImage, originalName, sameFrameCount } from './lib.mjs';

const gif = await readFile(new URL('./test/fixtures/three-frames.gif', import.meta.url));

test('keeps the CDN file name, extension included', () => {
  assert.equal(originalName('https://picasso-static.xiaohongshu.com/fe-platform/abc123.png'), 'abc123.png');
  assert.equal(originalName('https://x/y/abc123.gif?imageView2/2'), 'abc123.gif');
});

test('rejects a changed frame count', () => {
  assert.equal(sameFrameCount(12, 12), true);
  assert.equal(sameFrameCount(12, 11), false);
});

test('PNG is WebP bytes under its original .png name', async () => {
  const dir = await mkdtemp(path.join(tmpdir(), 'xhs-emoji-'));
  const png = await sharp({ create: { width: 8, height: 8, channels: 4, background: '#ff0000' } }).png().toBuffer();
  const result = await convertImage(png, 'abc.png', dir, dir);
  const meta = await sharp(await readFile(path.join(dir, 'abc.png'))).metadata();
  assert.equal(meta.format, 'webp');
  assert.equal(result.localFile, 'abc.png');
});

test('a GIF keeps its source name and only emits WebP when frame counts agree', async () => {
  const dir = await mkdtemp(path.join(tmpdir(), 'xhs-emoji-'));
  const src = await sharp(gif, { animated: true }).metadata();
  const result = await convertImage(gif, 'abc.gif', dir, path.join(dir, 'sources'));
  assert.equal(result.localFile, 'abc.gif');
  assert.equal((await readFile(path.join(dir, 'sources', 'abc.gif'))).length, gif.length);
  assert.equal(result.frames, src.pages ?? 1);
  assert.ok(['gif-webp', 'gif-fallback'].includes(result.kind));
});
