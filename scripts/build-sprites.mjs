// GIF → Godot 용 프레임 시트(WebP) 변환 + 데이터 복사. 원본 GIF 는 건드리지 않는다.
//   data/<세트>/*.json            → godot/data/<세트>/*.json
//   <gifRoot>/<폴더>/<파일>.gif   → godot/sprites/<세트>/<파일>.webp (크게 보기), <파일>_t.webp (목록)
//   godot/data/<세트>/sprites.json : 파일별 { cols, rows, frames, fw, fh, fps } (big / thumb)
// 사용: node scripts/build-sprites.mjs [--force] [--set=세트]
import sharp from 'sharp';
import { existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync, copyFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = fileURLToPath(new URL('../', import.meta.url));
const FORCE = process.argv.includes('--force');
const requestedSet = process.argv.find((arg) => arg.startsWith('--set='))?.slice('--set='.length);
const SIZES = { big: { long: 384, maxFrames: 30 }, thumb: { long: 160, maxFrames: 12 } };
const DETAILED_SPRITES = {
  '0131_lapras': { big: { long: 448, maxFrames: 89 }, thumb: { long: 192, maxFrames: 30 } },
  '0131_lapras-gmax': { big: { long: 384, maxFrames: 68 }, thumb: { long: 192, maxFrames: 34 } },
  '0468_togekiss': { big: { long: 448, maxFrames: 48 }, thumb: { long: 192, maxFrames: 24 } },
};
const SHARED_FORM_CANVASES = {
  '0778_mimikyu_busted': { width: 442, height: 503 },
};

// Use a single frame-relative bound for the whole animation so that it never zooms between poses.
async function contentBounds(dst, { cols, frames, fw, fh }) {
  const { data, info } = await sharp(dst).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
  let left = fw, top = fh, right = -1, bottom = -1;
  for (let frame = 0; frame < frames; frame++) {
    const xOffset = (frame % cols) * fw;
    const yOffset = Math.floor(frame / cols) * fh;
    for (let y = 0; y < fh; y++) {
      let pixel = ((yOffset + y) * info.width + xOffset) * 4 + 3;
      for (let x = 0; x < fw; x++, pixel += 4) {
        if (data[pixel] <= 12) continue;
        left = Math.min(left, x); right = Math.max(right, x);
        top = Math.min(top, y); bottom = Math.max(bottom, y);
      }
    }
  }
  if (right < left) return [0, 0, fw, fh];
  const margin = Math.max(1, Math.ceil(Math.max(fw, fh) * 0.015));
  left = Math.max(0, left - margin);
  top = Math.max(0, top - margin);
  right = Math.min(fw, right + margin + 1);
  bottom = Math.min(fh, bottom + margin + 1);
  return [left, top, right - left, bottom - top];
}

function shareFormBounds(sprites, files) {
  for (const size of ["big", "thumb"]) {
    const forms = files.map(file => sprites[file]?.[size]);
    if (forms.some(form => !form) || forms.some(form => form.fw !== forms[0].fw || form.fh !== forms[0].fh)) continue;
    const boxes = forms.map(form => form.contentBounds);
    const left = Math.min(...boxes.map(box => box[0]));
    const top = Math.min(...boxes.map(box => box[1]));
    const right = Math.max(...boxes.map(box => box[0] + box[2]));
    const bottom = Math.max(...boxes.map(box => box[1] + box[3]));
    for (const form of forms) form.sharedBounds = [left, top, right - left, bottom - top];
  }
}

async function sheet(src, dst, { long, maxFrames }, previous, detailed, canvas) {
  const meta = await sharp(src).metadata();
  const pages = meta.pages ?? 1, w = meta.width, h = meta.pageHeight ?? meta.height;
  const step = Math.max(1, Math.ceil(pages / maxFrames));
  const idx = []; for (let i = 0; i < pages; i += step) idx.push(i);
  const canvasW = canvas?.width ?? w, canvasH = canvas?.height ?? h;
  const k = long / Math.max(canvasW, canvasH), fw = Math.round(canvasW * k), fh = Math.round(canvasH * k);
  const frameScale = Math.min(fw / w, fh / h);
  const frameW = canvas ? Math.round(w * frameScale) : fw;
  const frameH = canvas ? Math.round(h * frameScale) : fh;
  const cols = Math.min(Math.ceil(Math.sqrt(idx.length)), Math.floor(4096 / fw));
  const rows = Math.ceil(idx.length / cols);
  const delay = (meta.delay?.[0] || 30) * step;
  const out = { cols, rows, frames: idx.length, fw, fh, fps: Math.round((1000 / delay) * 10) / 10 };
  if (detailed) {
    let elapsed = 0;
    out.frameEndsMs = idx.map((start, i) => {
      const end = idx[i + 1] ?? pages;
      for (let frame = start; frame < end; frame++) elapsed += meta.delay?.[frame] || 30;
      return elapsed;
    });
  }
  const hasCurrentSettings = (!detailed && !canvas) || Object.keys(out).every(key => JSON.stringify(previous?.[key]) === JSON.stringify(out[key]));
  if (!FORCE && hasCurrentSettings && existsSync(dst) && statSync(dst).mtimeMs > statSync(src).mtimeMs) {
    out.contentBounds = previous?.contentBounds ?? await contentBounds(dst, out);
    return out;
  }
  const comps = [];
  for (let n = 0; n < idx.length; n++) {
    const input = await sharp(src, { page: idx[n] }).resize(frameW, frameH, { fit: 'fill' }).ensureAlpha().png().toBuffer();
    comps.push({ input, left: (n % cols) * fw + Math.floor((fw - frameW) / 2), top: Math.floor(n / cols) * fh + fh - frameH });
  }
  await sharp({ create: { width: cols * fw, height: rows * fh, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
    .composite(comps).webp({ quality: detailed ? 96 : 82, alphaQuality: detailed ? 100 : 90 }).toFile(dst);
  out.contentBounds = await contentBounds(dst, out);
  return out;
}

for (const set of requestedSet ? [requestedSet] : readdirSync(join(ROOT, 'data'))) {
  const dir = join(ROOT, 'data', set);
  if (!existsSync(join(dir, 'species.json'))) continue;
  const outData = join(ROOT, 'godot/data', set), outSpr = join(ROOT, 'godot/sprites', set);
  mkdirSync(outData, { recursive: true }); mkdirSync(outSpr, { recursive: true });
  for (const f of readdirSync(dir)) if (f.endsWith('.json')) copyFileSync(join(dir, f), join(outData, f));

  const sp = JSON.parse(readFileSync(join(dir, 'species.json'), 'utf8'));
  const gifRoot = join(ROOT, sp.gifRoot);
  const folders = readdirSync(gifRoot).filter((d) => /^\d{4}_/.test(d));
  const manifest = join(outData, 'sprites.json');
  const previous = existsSync(manifest) ? JSON.parse(readFileSync(manifest, 'utf8')) : {};
  const sprites = {};
  let made = 0, missing = 0;
  for (const s of sp.species) {
    const folder = folders.find((d) => d.startsWith(String(s.no).padStart(4, '0') + '_'));
    for (const form of s.forms) {
      if (!form.file || form.file.startsWith("emblem:")) continue;
      const src = folder ? join(gifRoot, folder, form.file + '.gif') : '';
      if (!src || !existsSync(src)) { console.warn(`  없음: ${form.file}.gif`); missing++; continue; }
      const detailed = DETAILED_SPRITES[form.file];
      const canvas = SHARED_FORM_CANVASES[form.file];
      const sizes = detailed ?? SIZES;
      sprites[form.file] = {
        big: await sheet(src, join(outSpr, form.file + '.webp'), sizes.big, previous[form.file]?.big, detailed, canvas),
        thumb: await sheet(src, join(outSpr, form.file + '_t.webp'), sizes.thumb, previous[form.file]?.thumb, detailed, canvas),
      };
      made++;
    }
  }
  shareFormBounds(sprites, ["0778_mimikyu_base", "0778_mimikyu_busted"]);
  writeFileSync(manifest, JSON.stringify(sprites));
  const bytes = readdirSync(outSpr).filter((f) => f.endsWith('.webp')).reduce((a, f) => a + statSync(join(outSpr, f)).size, 0);
  console.log(`${set}: 그림 ${made}개 (없음 ${missing}), 시트 합계 ${(bytes / 1e6).toFixed(1)}MB`);
}
