import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';

export const DETAIL_URL = 'https://edith.xiaohongshu.com/api/im/redmoji/detail';
export const IMAGE_WIDTH = 128;

/** Keep the name the official CDN gave us, including its extension. */
export function originalName(url) {
  const name = decodeURIComponent(new URL(url).pathname.split('/').pop() ?? '');
  if (!name || name === '.' || name === '..' || /[\\/\x00-\x1f]/.test(name) || name.length>255) {
    throw new Error(`no usable file name in ${url}`);
  }
  return name;
}

/** WebP pages must equal the GIF's pages; anything else is a failed conversion. */
export function sameFrameCount(expected, actual) {
  return expected === actual;
}

async function animated(source) {
  const input = await sharp(source, { animated: true, limitInputPixels: 64_000_000 }).metadata();
  const frames = input.pages ?? 1;
  const bytes = await sharp(source, { animated: true, limitInputPixels: 64_000_000 })
    .resize({ width: IMAGE_WIDTH, withoutEnlargement: true })
    .webp({ quality: 72, effort: 5, loop: input.loop ?? 0, delay: input.delay, smartSubsample: true })
    .toBuffer();
  const written = await sharp(bytes).metadata();
  if (!sameFrameCount(frames, written.pages ?? 1)) {
    throw new Error(`frame count ${frames} -> ${written.pages ?? 1}`);
  }
  if (input.delay && JSON.stringify(written.delay)!==JSON.stringify(input.delay)) throw new Error('frame delays changed');
  if (input.loop!==undefined && written.loop!==input.loop) throw new Error('animation loop changed');
  return { bytes, frames };
}

async function still(source) {
  const bytes = await sharp(source, { limitInputPixels: 64_000_000 })
    .resize({ width: IMAGE_WIDTH, withoutEnlargement: true })
    .webp({ quality: 80, effort: 5, smartSubsample: true })
    .toBuffer();
  return { bytes, frames: 1 };
}

/**
 * Compress one downloaded emoji without renaming it.
 * PNG/JPEG/WebP stills become WebP bytes under the original file name.
 * GIFs keep their original bytes in `sourceDir`; a converted animated WebP
 * reuses the same name. If the frame count changes, the original GIF is the
 * output, so the chat still shows the uncorrupted animation.
 */
export async function convertImage(source, name, outputDir, sourceDir) {
  await mkdir(outputDir, { recursive: true });
  await mkdir(sourceDir, { recursive: true });
  const target = path.join(outputDir, name);
  const metadata = await sharp(source, { animated: true, limitInputPixels: 64_000_000 }).metadata();
  const format = metadata.format;

  if (format === 'gif') {
    const saved = path.join(sourceDir, name);
    await writeFile(saved, source);
    try {
      const result = await animated(source);
      await writeFile(target, result.bytes);
      return { localFile: name, frames: result.frames, kind: 'gif-webp', source: saved };
    } catch (error) {
      await writeFile(target, source);
      return { localFile: name, frames: metadata.pages ?? 1, kind: 'gif-fallback', source: saved, reason: error.message };
    }
  }

  if (format === 'webp') {
    // Already WebP; keep the exact bytes and name.
    await writeFile(target, source);
    return { localFile: name, frames: metadata.pages ?? 1, kind: 'webp-copy' };
  }

  const result = await still(source);
  await writeFile(target, result.bytes);
  return { localFile: name, frames: 1, kind: 'webp', source: null };
}
