// Rebuild the workshop's 24-unit SVG strokes and talent medallions.
// With Node 22 and sharp 0.35.5 available, run node tools/workshop_glyphs.cjs.
// Pass --check to compare decoded PNGs without writing any files. The
// distributed mod loads the PNGs directly and has no dependency on Node.
'use strict';
const path = require('node:path');
const sharp = require('sharp');
const output = path.resolve(__dirname, '../mods/SynthesisAssist/Scripts');
const size = 64;

const icons = {
  moon: 'M20 15a9 9 0 0 1-11-12 10 10 0 1 0 11 12Z M18 3v6m-3-3h6',
  day: 'M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0ZM12 1v3m0 16v3M1 12h3m16 0h3M4 4l2 2m12 12 2 2M4 20l2-2M18 6l2-2',
  pair: 'M10 5H4M6 5v6l-4 7q-1 3 2 3h8q3 0 1-3l-4-7V5 M4 15h7 M14 3h6m-5 0v7l-2 3m5-10v7l4 7q1 3-2 3h-3m-2-6h5',
  rule: 'M3 6h4m4 0h10M3 12h10m4 0h4M3 18h4m4 0h10M7 4h4v4H7zM13 10h4v4h-4zM7 16h4v4H7z',
  book: 'M12 6Q6 3 2 5v14q6-2 10 1 4-3 10-1V5q-4-2-10 1v14M5 9l4 1m-4 3 4 1m6-4 4-1m-4 5 4-1',
  paw: 'M7 12q5-6 10 0l3 4q2 6-4 5l-4-1-4 1q-6 1-4-5ZM10 5q0 5-3 2T7 2q3-1 3 3M14 5q0 5 3 2t0-5q-3-1-3 3M4 9q1 4-1 3T1 8q1-2 3 1M20 9q-1 4 1 3t2-4q-1-2-3 1',
  star: 'M12 2l3 7 7 3-7 3-3 7-3-7-7-3 7-3Z',
  x: 'm6 6 12 12M18 6 6 18',
  tick: 'm4 12 5 5L20 6',
  right: 'm9 5 7 7-7 7',
  left: 'm15 5-7 7 7 7',
  down: 'm5 9 7 7 7-7',
  up: 'm5 15 7-7 7 7',
  sun: 'M12 3v18M3 12h18M5 5l14 14M5 19 19 5M12 6l5 6-5 6-5-6Z',
  lock: 'M6 10h12q2 0 2 2v7q0 2-2 2H6q-2 0-2-2v-7q0-2 2-2m1 0V7a5 5 0 0 1 10 0v3m-5 5v2',
  path: 'M7 3H3v5h4zM21 3h-4v5h4zM14 16h-4v5h4zM5 8v4h14V8m-7 4v4',
  target: 'M21 12a9 9 0 1 1-9-9m5 9a5 5 0 1 1-5-5m0 5 6-6 4 0-3-1-1-3-1 5',
  plus: 'M5 12h14M12 5v14',
  minus: 'M5 12h14',
  back: 'm10 5-7 7 7 7m-7-7h12q6 0 6 7',
  sword: 'm8 12 9-9 4-1-1 5-9 9M5 9l10 10M9 15l-6 6M2 18l4 4',
  shield: 'M12 2 3 6q0 12 9 16 9-4 9-16Zm0 1v18',
  heart: 'M12 21 3 12Q-2 4 6 3q3 0 6 4 3-4 6-4 8 1 3 9Z',
  wing: 'M3 21 18 6M8 16Q4 7 22 2L19 9l-5 2 3 1q-3 6-9 4Z',
  refresh: 'M20 9a8.5 8.5 0 1 0-.7 9M20 3v6h-6',
  gem: 'm7 3-5 7 10 12 10-12-5-7ZM2 10h20M12 3l-4 7 4 12 4-12Z',
  box: 'M4 4h10m6 8v7q0 2-2 2H5q-2 0-2-2V6q0-2 2-2M8 11l4 4 10-11',
  cross: 'm3 3 18 18M3 9V3h6m12 0L3 21m12-18h6v6',
  evo: 'm5 12 7-7 7 7m-14 7 7-7 7 7',
  arrow: 'M3 12h18m-7-7 7 7-7 7',
  warning: 'M12 3 2 21h20ZM12 10v5m0 2v.3',
  save: 'M4 3h13l4 4v14H3V3Zm3 18v-8h10v8M8 3v5h8V3',
  search: 'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0Zm-2 5 6 6',
  history: 'M3 4v6h6M3 10a9 9 0 1 1 .9 7m8-10v6l4 2',
  flag: 'M5 22V3q4-2 8 0t8 0v11q-4 2-8 0t-8 0'
};

const gradients = {
  orange: ['#ee9851', '#b63b29'],
  blue: ['#79c4ee', '#255ea5'],
  green: ['#4fb898', '#0e695e'],
  violet: ['#9c97ec', '#5743ae'],
};
const talents = {
  sword: ['sword', 'orange'],
  shield: ['shield', 'blue'],
  heart: ['heart', 'green'],
  wing: ['wing', 'violet'],
  star: ['star', 'violet'],
  gem: ['gem', 'violet'],
  hp: ['heart', 'orange'],
  guard: ['shield', 'green'],
};

function svg(name, background) {
  const widths = { pair: 1.55, rule: 1.55, book: 1.55, paw: 1.55, tick: 3.1 };
  let disk = '';
  if (background) {
    const [top, bottom] = gradients[background];
    const axis = background === 'orange'
      ? 'x1="21.9%" y1="-10.2%" x2="78.1%" y2="110.2%"'
      : 'x1="0%" y1="0%" x2="0%" y2="100%"';
    disk = `<defs><linearGradient id="t" ${axis}>
        <stop stop-color="${top}"/><stop offset="1" stop-color="${bottom}"/>
      </linearGradient></defs><circle cx="12" cy="12" r="12" fill="url(#t)"/>`;
  }
  // The 34-unit medallion contains a 19 * 1.13 unit line icon.
  const scale = background ? 19 * 1.13 / 34 : 1;
  return Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 24 24">
    ${disk}
    <path transform="translate(12 12) scale(${scale}) translate(-12 -12)" d="${icons[name]}" fill="none"
      stroke="${background ? '#fffceb' : 'white'}" stroke-width="${widths[name] || 1.8}"
      stroke-linecap="round" stroke-linejoin="round"/>
  </svg>`);
}

async function build(check) {
  const glyphs = Object.keys(icons).map(name => [name, name]);
  for (const [id, spec] of Object.entries(talents)) glyphs.push(['skill_' + id, ...spec]);
  for (const [id, name, background] of glyphs) {
    const filename = path.join(output, 'glyph_' + id + '.png');
    const pixels = await sharp(svg(name, background)).ensureAlpha().raw().toBuffer();
    // Preserve white even in transparent texels so linear sampling doesn't
    // introduce a dark fringe when Slate tints an icon at a small size.
    if (!background) {
      for (let i = 0; i < pixels.length; i += 4) pixels.fill(255, i, i + 3);
    }
    if (check) {
      const { info, data } = await sharp(filename).raw().toBuffer({ resolveWithObject: true });
      if (info.width !== size || info.height !== size || info.channels !== 4 || !data.equals(pixels))
        throw new Error('Workshop glyph differs from source: ' + filename);
    } else {
      await sharp(pixels, { raw: { width: size, height: size, channels: 4 } })
        .png({ compressionLevel: 9 }).toFile(filename);
    }
  }
  console.log(`${check ? 'Verified' : 'Built'} ${glyphs.length} workshop glyphs`);
}

build(process.argv.includes('--check')).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
