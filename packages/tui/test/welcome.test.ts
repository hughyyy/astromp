import { afterEach, beforeAll, describe, expect, it, vi } from "bun:test";
import type { NativeChild, NativeNode } from "@oh-my-pi/pi-tui/native/node";
import { ASTRO_LOGO, pickWeightedTip, WelcomeComponent } from "@oh-my-pi/pi-tui/prompt/welcome";
import { initTheme, theme } from "@oh-my-pi/pi-tui/theme";
import { visibleWidth } from "@oh-my-pi/pi-tui";

function isNativeNode(child: NativeChild): child is NativeNode {
	return typeof child === "object" && child !== null && "k" in child;
}

/** Every span text in a native description, depth-first so visual order holds. */
function spanTexts(node: NativeNode): string[] {
	const spans = (node.p as { spans?: readonly { t?: string }[] } | undefined)?.spans ?? [];
	const own = spans.flatMap(span => (span.t === undefined ? [] : [span.t]));
	const children = (node.c ?? []).flatMap(child => (isNativeNode(child) ? spanTexts(child) : []));
	return [...own, ...children];
}

describe("WelcomeComponent", () => {
	beforeAll(async () => {
		await initTheme(false);
	});

	afterEach(() => {
		vi.restoreAllMocks();
	});

	it("natively lays the astro art above the version", () => {
		const text = spanTexts(new WelcomeComponent("18.4.12").describe({} as never));
		const start = text.indexOf(ASTRO_LOGO[0]);
		expect(start).toBeGreaterThanOrEqual(0);
		expect(text.slice(start, start + ASTRO_LOGO.length)).toEqual([...ASTRO_LOGO]);
		expect(text[start + ASTRO_LOGO.length]).toBe("hughyyy/astromp v42.0.69 [hardened]");
	});

	it("selects standard tip when preset is not unicode", () => {
		vi.spyOn(theme, "getSymbolPreset").mockReturnValue("nerd");

		const welcome = new WelcomeComponent("1.0.0");
		expect(welcome.tip).not.toBe("Please use nerdfont 😭.");
		expect(welcome.tip).toBeDefined();
	});

	it("selects nerdfont tip with 10% probability under unicode preset", () => {
		vi.spyOn(theme, "getSymbolPreset").mockReturnValue("unicode");

		// 9% chance => selects special tip
		vi.spyOn(Math, "random").mockReturnValue(0.09);
		const welcomeSpecial = new WelcomeComponent("1.0.0");
		expect(welcomeSpecial.tip).toBe("Please use nerdfont 😭.");

		// 10% chance => selects regular tip
		vi.spyOn(Math, "random").mockReturnValue(0.1);
		const welcomeRegular = new WelcomeComponent("1.0.0");
		expect(welcomeRegular.tip).not.toBe("Please use nerdfont 😭.");
		expect(welcomeRegular.tip).toBeDefined();
	});

	it("weights [NEW] tips above ordinary tips in selection", () => {
		// Data-independent: tips.txt may legitimately carry zero "[NEW]" tips, so
		// exercise the weighting contract on a synthetic list.
		const tips = ["plain one", "shiny thing [NEW]", "plain two"] as const;

		const counts = new Map<string, number>();
		const samples = 10_000;
		for (let i = 0; i < samples; i++) {
			const tip = pickWeightedTip(tips, (i + 0.5) / samples); // sweep the selection domain uniformly
			counts.set(tip, (counts.get(tip) ?? 0) + 1);
		}

		let newMax = 0;
		let ordinaryMax = 0;
		for (const [tip, count] of counts) {
			if (/\[NEW\]\s*$/.test(tip)) newMax = Math.max(newMax, count);
			else ordinaryMax = Math.max(ordinaryMax, count);
		}

		// A "[NEW]" tip carries a >1 weight, so it covers strictly more of the
		// uniform selection domain than any single ordinary tip.
		expect(newMax).toBeGreaterThan(0);
		expect(newMax).toBeGreaterThan(ordinaryMax);
		expect(pickWeightedTip([], 0.5)).toBe("");
	});

	it("centers the art block and every tip line in the terminal width", () => {
		const columns = 140;
		const rows = new WelcomeComponent("1.0.0").render(columns).map(row => Bun.stripANSI(row).trimEnd());
		const indent = (row: string) => visibleWidth(row) - visibleWidth(row.trimStart());
		const expectCentered = (row: string, width: number) =>
			expect(Math.abs(indent(row) - (width - visibleWidth(row)))).toBeLessThanOrEqual(1);

		// The art rows share one left edge (shifted at most by a glyph's own
		// leading space); the block centers in the terminal.
		const art = rows.slice(0, ASTRO_LOGO.length);
		const indents = art.map(indent);
		expect(Math.max(...indents) - Math.min(...indents)).toBeLessThanOrEqual(1);
		const artWidth = Math.max(...ASTRO_LOGO.map(visibleWidth));
		expect(Math.abs(Math.min(...indents) - (columns - artWidth) / 2)).toBeLessThanOrEqual(1);

		// The version centers under the art block; each tip line centers on its own.
		const version = rows[ASTRO_LOGO.length] ?? "";
		expect(
			Math.abs(indent(version) - Math.min(...indents) - (artWidth - visibleWidth(version.trimStart())) / 2),
		).toBeLessThanOrEqual(1);
		const below = rows.slice(rows.findIndex(row => row.includes("Tip: "))).filter(row => row.length > 0);
		expect(below.length).toBeGreaterThanOrEqual(1);
		for (const row of below) expectCentered(row, columns);
	});

	it("drops the tip below 50 columns", () => {
		const text = (columns: number) => Bun.stripANSI(new WelcomeComponent("1.0.0").render(columns).join("\n"));
		expect(text(50)).toContain("Tip: ");
		expect(text(49)).not.toContain("Tip: ");
		expect(text(49)).toContain("v42.0.69");
	});

	it("uses the big astro row when it fits, the compact mark when it does not", () => {
		const rows = (columns: number) => new WelcomeComponent("1.0.0").render(columns).map(row => Bun.stripANSI(row));
		const bigMarker = ASTRO_LOGO[2] ?? "";
		expect(bigMarker.length).toBeGreaterThan(0);

		// 41 art columns + the 2-column content margin, with the version underneath.
		const wide = rows(43).join("\n");
		expect(wide).toContain(bigMarker.trim());
		expect(wide).toContain("hughyyy/astromp v42.0.69 [hardened]");

		// 19 compact columns + the margin: the full row no longer fits, and below
		// 37 columns the version line (35 + 2 margin) falls back to its short form.
		const compact = rows(21).join("\n");
		expect(compact).toContain("▄▀█");
		expect(compact).not.toContain(bigMarker.trim());
		expect(compact).toContain("v42.0.69");
		expect(compact).not.toContain("[hardened]");
		expect(rows(36).join("\n")).not.toContain("[hardened]");
		expect(rows(37).join("\n")).toContain("hughyyy/astromp v42.0.69 [hardened]");

		expect(rows(20).join("\n").trim()).toBe("");
	});
});
