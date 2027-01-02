// Register the approved idle drawings and the ImageGen stride and fall sheets.
// Same NODE_PATH / sharp installation as pack_operator_bosses.cjs.
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const root = path.resolve(__dirname, '../..');
const src = path.join(root, 'art_source/generated/squad');
const output = path.join(root, 'resources/texture');
const cell = 384, cols = 6, grid = 84, height = 64;
const width = cols * cell;
const atlas = Buffer.alloc(width * cell * 5 * 4);

async function read(name) {
    const {data, info} = await sharp(path.join(src, 'skull_' + name + '.png'))
        .ensureAlpha().raw().toBuffer({resolveWithObject: true});
    return {data, w: info.width, h: info.height};
}

// Register by hood centre and sole, never by the extent of the gun or cape.
// Each entry describes a source pivot, ground line and pixel spacing.
function sample(sheet, cx, ground, dx, dy, rows = height) {
    const pixels = Buffer.alloc(grid * height * 4);
    for (let y = height - rows; y < height; ++y) {
        const v = Math.floor(ground + (y + .5 - height) * dy);
        for (let x = 0; x < grid; ++x) {
            const u = Math.floor(cx + (x + .5 - grid / 2) * dx);
            if (u < 0 || v < 0 || u >= sheet.w || v >= sheet.h) continue;
            const offset = (v * sheet.w + u) * 4;
            if (sheet.data[offset + 3] < 128) continue;
            const target = (y * grid + x) * 4;
            sheet.data.copy(pixels, target, offset, offset + 3);
            pixels[target + 3] = 255;
        }
    }
    return pixels;
}

// The runtime uses a 288-texel height and (192,320) anchor at every pose.
function register(index, pixels) {
    const x0 = index % cols * cell + 192;
    const y0 = Math.floor(index / cols) * cell + 32;
    for (let y = 0; y < 288; ++y) {
        const row = Math.floor((y + .5) / 4.5) * grid;
        for (let x = -189; x < 189; ++x) {
            const offset = (row + Math.floor((x + .5) / 4.5) + grid / 2) * 4;
            atlas.writeUInt32LE(pixels.readUInt32LE(offset), ((y0 + y) * width + x0 + x) * 4);
        }
    }
}

async function build() {
    const [side, five, bases, steps, depth] = await Promise.all(
        ['side', 'five', 'poses', 'steps', 'depth'].map(read));
    // Reproduce both 64px review viewports, translating by whole logical pixels.
    const view = (sheet, centre, shift, floor, h) => {
        const dy = h / height, dx = dy / 1.16;
        return sample(sheet, centre - shift * dx, floor, dx, dy);
    };
    const right = view(side, 736, 10, 1088, 970);
    const down = view(five, 725, 9, 1091, 971);
    const rightBody = sample(bases, 334, 597, 7.7, 565 / 64);
    const downBody = sample(bases, 937, 597, 7.7, 562 / 64);
    const back = sample(bases, 316, 1233, 7.45, 578 / 64);
    // Match faces when the launcher becomes an independently aimed object.
    right.copy(rightBody, 0, 0, grid * 32 * 4);
    down.copy(downBody, 0, 0, grid * 32 * 4);
    right.copy(rightBody, grid * 49 * 4, grid * 49 * 4);
    down.copy(downBody, grid * 49 * 4, grid * 49 * 4);
    const legs = [
        [233, 570, 911, 1235].map((cx, i) => sample(steps, cx, 325, i % 2 ? 4.3 : 5.0, 5.25, 18)),
        [215, 547, 881, 1212].map((cx, i) => sample(depth, cx, [353,349,354,349][i], 4.65, 5.35, 18)),
        [217, 548, 880, 1213].map((cx, i) => sample(depth, cx, [693,698,695,696][i], 4.35, 5.3, 22))
    ];
    // The two profile contacts have similar silhouettes. Shade the retreating
    // boot on key one and the advancing boot on key three to alternate weight.
    for (let y = 52; y < height; ++y) {
        for (let x = 0; x < grid; ++x) {
            const offset = (y * grid + x) * 4;
            const far = legs[0][x < grid / 2 ? 0 : 2];
            const near = legs[0][x < grid / 2 ? 2 : 0];
            for (let c = offset; c < offset + 3; ++c) {
                far[c] = Math.round(far[c] * .63);
                near[c] = Math.min(255, Math.round(near[c] * 1.12));
            }
        }
    }
    // The weapon-free set also drives the bomb carrier, crouch and swing.
    for (const [group, base, gait] of [[0,rightBody,0], [1,downBody,1], [2,back,2],
                                       [3,right,0], [4,down,1]]) {
        register(group * 5, base);
        for (let phase = 0; phase < 4; ++phase) {
            const frame = Buffer.from(base);
            const seam = (gait === 2 ? 42 : 49) * grid * 4;
            legs[gait][phase].copy(frame, seam, seam);
            register(group * 5 + 1 + phase, frame);
        }
    }
    for (const [idx, cx, floor, h] of [[25,222,1044,56], [26,538,1044,50],
                                        [27,873,1044,46], [28,1228,1037,39]]) {
        register(idx, sample(depth, cx, floor, 4.55, 5.3, h));
    }
    // Quantise as one image, without diffusion across animation frames.
    const raw = {width, height: cell * 5, channels: 4};
    let png;
    for (let quality = 82; quality >= 60; quality -= 2) {
        png = await sharp(atlas, {raw}).png({palette: true, quality, dither: 0, effort: 9}).toBuffer();
        const palette = png.indexOf('PLTE');
        if (palette > 4 && png.readUInt32BE(palette - 4) <= 97 * 3) break;
        png = null;
    }
    if (!png) throw new Error('Skull atlas exceeds 96 opaque colours');
    fs.writeFileSync(path.join(output, 'floor2/reunion_skullshatterer.png'), png);
    await sharp(png).extract({left: 5 * cell, top: 0, width: cell, height: cell})
        .png().toFile(path.join(output, 'squad/skull_standing.png'));
}
build().catch(error => { console.error(error); process.exitCode = 1; });
