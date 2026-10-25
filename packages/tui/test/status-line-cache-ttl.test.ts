import { beforeAll, describe, expect, it } from "bun:test";
import { stripVTControlCharacters } from "node:util";
import { formatCacheTtlRemaining, renderSegment } from "../src/status-line/segments";
import type { SegmentContext } from "../src/status-line/types";
import { initTheme } from "../src/theme";

beforeAll(async () => {
	await initTheme();
});

function ttlCtx(options: { cacheRead?: number; cacheWrite?: number; input?: number; remainingMs?: number }): SegmentContext {
	return {
		usageStats: {
			input: options.input ?? 0,
			output: 0,
			cacheRead: options.cacheRead ?? 0,
			cacheWrite: options.cacheWrite ?? 0,
			premiumRequests: 0,
			cost: 0,
			tokensPerSecond: null,
		},
		cacheTtl: options.remainingMs === undefined ? undefined : { remainingMs: options.remainingMs },
		session: {} as never,
	} as unknown as SegmentContext;
}

describe("formatCacheTtlRemaining", () => {
	it("formats minutes and seconds as 2m30s", () => {
		expect(formatCacheTtlRemaining(150_000)).toBe("2m30s");
	});

	it("formats sub-minute counts as plain seconds", () => {
		expect(formatCacheTtlRemaining(45_000)).toBe("45s");
	});

	it("formats hours as 1h05m", () => {
		expect(formatCacheTtlRemaining(3_900_000)).toBe("1h05m");
	});

	it("clamps to zero and rounds up partial seconds", () => {
		expect(formatCacheTtlRemaining(-1000)).toBe("0s");
		expect(formatCacheTtlRemaining(1)).toBe("1s");
	});
});

describe("cache_ttl status-line segment", () => {
	it("is hidden until the session exchanges cache tokens", () => {
		const rendered = renderSegment("cache_ttl", ttlCtx({}));
		expect(rendered.visible).toBe(false);
		expect(rendered.content).toBe("");
	});

	it("renders the countdown and hit rate as 2m30s (89.5%)", () => {
		const ctx = ttlCtx({ cacheRead: 855, cacheWrite: 40, input: 60, remainingMs: 150_000 });
		const rendered = renderSegment("cache_ttl", ctx);
		expect(rendered.visible).toBe(true);
		expect(stripVTControlCharacters(rendered.content)).toContain("2m30s");
		expect(stripVTControlCharacters(rendered.content)).toContain("(89.5%)");
	});

	it("treats pure cache writes as a 0% hit rate while the timer runs", () => {
		const ctx = ttlCtx({ cacheWrite: 100, remainingMs: 2000 });
		const rendered = renderSegment("cache_ttl", ctx);
		expect(stripVTControlCharacters(rendered.content)).toContain("2s");
		expect(stripVTControlCharacters(rendered.content)).toContain("(0.0%)");
	});

	it("renders the hit rate alone when the provider TTL is unknown", () => {
		const ctx = ttlCtx({ cacheRead: 10, cacheWrite: 0, input: 10 });
		const rendered = renderSegment("cache_ttl", ctx);
		expect(rendered.visible).toBe(true);
		expect(stripVTControlCharacters(rendered.content)).toContain("(50.0%)");
		expect(stripVTControlCharacters(rendered.content)).not.toContain("s");
	});
});
