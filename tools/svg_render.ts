#!/usr/bin/env bun
/**
 * svg_render.ts — author art as SVG, ship it as pixel art.
 *
 * WHY THIS EXISTS
 * ---------------
 * The game's art is drawn two ways today: hand-placed PIL rectangles in
 * tools/gen_*.py, and stacks of ColorRect nodes in GDScript. Both are "scripted
 * rendering" with the crudest primitive there is, which is why houses, castles and
 * props read as coloured boxes. SVG is the same idea with real primitives — Bezier
 * paths, gradients, round joins, clipping — at roughly a third of the source size.
 * A full cottage is ~1kB of SVG against ~30 lines of GDScript for seven flat rects.
 *
 * The output is NOT vector. Godot can import SVG (ThorVG), but the subset is limited
 * and the rest of the game is 32/64px pixel art on a warm palette. So this renders
 * the vector source down to a small raster and quantises it to a tight palette with
 * no dithering, which is how the result lands as pixel art rather than as a shrunk
 * illustration. Vector is the AUTHORING format; pixels are the shipping format.
 *
 * SEAMLESS TILES
 * --------------
 * A terrain tile that is merely drawn inside a 32x32 box shows a hard grid, because
 * nothing crosses the edge. The fix is to stamp the motif 3x3 and crop the middle
 * cell: anything that overflows one copy's box reappears from the opposite side of
 * the crop, which is wrapping by construction rather than by eye. `tile` wraps both
 * axes; `tileX` wraps horizontally only, for a surface tile whose lit top edge must
 * NOT reappear along its bottom.
 *
 * <defs> is hoisted out of the repeat and emitted once. Nine copies of a gradient id
 * would be nine duplicate ids, and url(#id) then resolves to whichever the renderer
 * saw last.
 *
 * Usage:
 *   bun tools/svg_render.ts --all              # render everything in the manifest
 *   bun tools/svg_render.ts --only tile_cave_dirt
 *   bun tools/svg_render.ts --all --preview    # also write 4x4 seam-check sheets
 */

import { $ } from "bun";
import sharp from "sharp";
import { mkdir, readFile, writeFile, rm } from "node:fs/promises";
import { existsSync } from "node:fs";
import path from "node:path";

const ROOT = path.resolve(import.meta.dir, "..");
const SVG_DIR = path.join(ROOT, "tools/svg");
const MANIFEST = path.join(SVG_DIR, "manifest.json");
const PREVIEW_DIR = path.join(ROOT, "tools/svg/preview");

/** Supersample factor before the downsample. High enough that a 32px tile's curves
 *  resolve, low enough that rsvg stays instant. 16 => a 32px tile renders at 512px. */
const SUPERSAMPLE = 16;

type Mode = "tile" | "tileX" | "sprite";

interface Entry {
	src: string;
	out: string;
	mode: Mode;
	/** Final pixel size of the shipped PNG, before `upscale`. */
	size: number;
	/** Palette size. Low is the point: it is what makes the result read as pixel art. */
	colours: number;
	/** Nearest-neighbour multiply after quantising. Summon sprites ship 64 logical at x2. */
	upscale?: number;
	/**
	 * Quarter-turn applied to the finished tile, for cheap variants.
	 *
	 * A square tile that wraps on both axes still wraps after a 90/180/270 rotation,
	 * so four files out of one drawing give four variants a terrain batch can pick
	 * between per cell. That matters more than it sounds: a single 32px tile repeated
	 * over a whole wall shows its crack network as a regular lattice, which is the
	 * exact "blocky" read we are trying to remove. Rotations break the lattice without
	 * four drawings and without any new source to keep in sync.
	 *
	 * Only legal for mode "tile". A tileX tile has a lit top edge; turn it and the
	 * light comes from the side.
	 */
	rotate?: 90 | 180 | 270;
	note?: string;
}

/**
 * Split the source into the three things the stamp treats differently.
 *
 * `defs` is emitted ONCE: nine copies of a gradient id are nine duplicate ids, and
 * url(#id) then resolves to whichever one the renderer happened to see last.
 *
 * `bg` (anything marked data-layer="bg") is also emitted once, UNDERNEATH every copy.
 * A full-bleed background rect left inside the repeat is painted nine times in
 * sequence, so copy 2's rect covers copy 1's stones and the overflow that makes the
 * tile seamless is erased by the very next copy. Hoisting it is what keeps the wrap.
 */
function parts(svg: string): { defs: string; bg: string; body: string } {
	const defs = [...svg.matchAll(/<defs>[\s\S]*?<\/defs>/g)].map((m) => m[0]).join("\n");
	const inner = svg.replace(/^[\s\S]*?<svg[^>]*>/, "").replace(/<\/svg>\s*$/, "");
	const bgRe = /<g[^>]*data-layer="bg"[^>]*>[\s\S]*?<\/g>|<(?:rect|path|circle|ellipse)[^>]*data-layer="bg"[^>]*\/>/g;
	const bg = [...inner.matchAll(bgRe)].map((m) => m[0]).join("\n");
	return {
		defs,
		bg,
		body: inner.replace(/<defs>[\s\S]*?<\/defs>/g, "").replace(bgRe, ""),
	};
}

/** Build the 3x3 (or 3x1) stamp sheet around the authored cell. */
function stamp(svg: string, cell: number, mode: Mode): { markup: string; sheet: number; crop: number } {
	const { defs, bg, body } = parts(svg);
	if (mode === "sprite") {
		return { markup: svg, sheet: cell, crop: 0 };
	}
	const cols = [-1, 0, 1];
	const rows = mode === "tile" ? [-1, 0, 1] : [0];
	const w = cell * cols.length;
	const h = cell * rows.length;
	const copies: string[] = [];
	for (const ry of rows) {
		for (const cx of cols) {
			const tx = (cx + 1) * cell;
			const ty = mode === "tile" ? (ry + 1) * cell : 0;
			copies.push(`<g transform="translate(${tx},${ty})">${body}</g>`);
		}
	}
	/** The hoisted background is stretched across the whole sheet, not just the crop,
	 *  so the copies on every side sit on the same base the middle one does. */
	const bgSheet = bg ? `<g transform="scale(${cols.length},${rows.length})">${bg}</g>` : "";
	const markup = `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${defs}${bgSheet}${copies.join("")}</svg>`;
	return { markup, sheet: w, crop: cell };
}

/**
 * Shared-clone hygiene: files under /home/shared/nfs must stay group-writable or
 * Radek's pre-commit hooks die with PermissionError. But most of these assets are
 * owned by `nobody` through NFS squash, so chmod by this account returns EPERM even
 * though the mode is ALREADY correct. A hard failure there aborted the render AFTER
 * the PNG had been written, which reported "FAIL" for art that had in fact shipped.
 * Only warn, and only when the mode actually needs fixing.
 */
async function keepGroupWritable(file: string): Promise<void> {
	const r = await $`chmod 664 ${file}`.quiet().nothrow();
	if (r.exitCode === 0) return;
	const st = await $`stat -c %a ${file}`.quiet().nothrow();
	const mode = st.stdout.toString().trim();
	if (/^[0-7][67][0-7]$/.test(mode)) return; // group already has write
	console.warn(`WARN  could not chmod ${file} (mode ${mode}): ${r.stderr.toString().trim()}`);
}

async function render(e: Entry, wantPreview: boolean): Promise<string> {
	const srcPath = path.join(SVG_DIR, e.src);
	if (!existsSync(srcPath)) throw new Error(`missing SVG source: ${srcPath}`);
	const svg = await readFile(srcPath, "utf8");

	const { markup, sheet, crop } = stamp(svg, e.size, e.mode);
	const tmp = path.join("/tmp", `svgr-${path.basename(e.src, ".svg")}-${process.pid}.svg`);
	const tmpPng = tmp.replace(/\.svg$/, ".png");
	await writeFile(tmp, markup);

	const sheetPx = sheet * SUPERSAMPLE;
	const heightPx = e.mode === "tileX" ? e.size * SUPERSAMPLE : sheetPx;
	const widthPx = e.mode === "sprite" ? e.size * SUPERSAMPLE : sheetPx;
	const conv = await $`rsvg-convert -w ${widthPx} -h ${heightPx} ${tmp} -o ${tmpPng}`.quiet().nothrow();
	if (conv.exitCode !== 0) {
		throw new Error(`rsvg-convert rc=${conv.exitCode}: ${conv.stderr.toString().trim()} (kept ${tmp})`);
	}

	let img = sharp(tmpPng);
	if (e.mode !== "sprite") {
		const off = crop * SUPERSAMPLE;
		img = img.extract({
			left: off,
			top: e.mode === "tile" ? off : 0,
			width: e.size * SUPERSAMPLE,
			height: e.size * SUPERSAMPLE,
		});
	}
	if (e.rotate && e.mode !== "tile") {
		throw new Error(`rotate is only legal for mode "tile" (${e.src} is ${e.mode})`);
	}
	let pipe = img.resize(e.size, e.size, { kernel: "lanczos3" });
	if (e.rotate) pipe = pipe.rotate(e.rotate);
	let buf = await pipe.png({ palette: true, colours: e.colours, dither: 0, effort: 10 }).toBuffer();

	if (e.upscale && e.upscale > 1) {
		const n = e.size * e.upscale;
		buf = await sharp(buf).resize(n, n, { kernel: "nearest" }).png({ palette: true, colours: e.colours, dither: 0, effort: 10 }).toBuffer();
	}

	const outPath = path.join(ROOT, e.out);
	await mkdir(path.dirname(outPath), { recursive: true });
	await writeFile(outPath, buf);
	await keepGroupWritable(outPath);

	if (wantPreview && e.mode !== "sprite") {
		await mkdir(PREVIEW_DIR, { recursive: true });
		const one = sharp(buf);
		const meta = await one.metadata();
		const unit = meta.width ?? e.size;
		const grid = 4;
		const composites = [];
		for (let y = 0; y < grid; y++) for (let x = 0; x < grid; x++) composites.push({ input: buf, left: x * unit, top: y * unit });
		const sheetBuf = await sharp({ create: { width: unit * grid, height: unit * grid, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
			.composite(composites)
			.png()
			.toBuffer();
		const pv = path.join(PREVIEW_DIR, `${path.basename(e.out, ".png")}-seam.png`);
		await sharp(sheetBuf).resize(unit * grid * 6, unit * grid * 6, { kernel: "nearest" }).png().toFile(pv);
		await keepGroupWritable(pv);
	}

	await rm(tmp, { force: true });
	await rm(tmpPng, { force: true });

	const meta = await sharp(buf).metadata();
	return `${e.out}  ${meta.width}x${meta.height}  ${buf.length}B  (${e.mode}, ${e.colours} colours)`;
}

const argv = process.argv.slice(2);
const all = argv.includes("--all");
const wantPreview = argv.includes("--preview");
const onlyIdx = argv.indexOf("--only");
const only = onlyIdx >= 0 ? argv[onlyIdx + 1] : null;

if (!all && !only) {
	console.error("usage: bun tools/svg_render.ts --all [--preview] | --only <name> [--preview]");
	process.exit(2);
}

const manifest: Entry[] = JSON.parse(await readFile(MANIFEST, "utf8"));
const picked = only ? manifest.filter((e) => path.basename(e.src, ".svg") === only || path.basename(e.out, ".png") === only) : manifest;
if (picked.length === 0) {
	console.error(`no manifest entry matches '${only}'`);
	process.exit(2);
}

let failed = 0;
for (const e of picked) {
	try {
		console.log("ok   " + (await render(e, wantPreview)));
	} catch (err) {
		failed++;
		console.error(`FAIL ${e.src}: ${(err as Error).message}`);
	}
}
console.log(failed === 0 ? `RENDERED ${picked.length} asset(s), 0 failures` : `RENDERED with ${failed} failure(s)`);
process.exit(failed === 0 ? 0 : 1);
