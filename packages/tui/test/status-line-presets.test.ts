import { describe, expect, it } from "bun:test";
import { STATUS_LINE_PRESETS } from "../src/status-line/presets";
import { CUSTOM_STATUS_LINE_DEFAULTS } from "../src/status-line/schema";

describe("status-line presets (Astro Harness fork)", () => {
	it("places token_rate immediately left of context_pct in every preset", () => {
		for (const [name, preset] of Object.entries(STATUS_LINE_PRESETS)) {
			for (const group of [preset.leftSegments, preset.rightSegments]) {
				if (!group.includes("context_pct")) continue;
				expect(
					group.filter(segment => segment === "token_rate" || segment === "context_pct"),
					`${name}: ${group.join(", ")}`,
				).toEqual(["token_rate", "context_pct"]);
			}
		}
	});

	it("places token_rate immediately left of context_pct in custom defaults", () => {
		expect(CUSTOM_STATUS_LINE_DEFAULTS.right.filter(s => s === "token_rate" || s === "context_pct")).toEqual([
			"token_rate",
			"context_pct",
		]);
	});

	it("places cache_ttl immediately left of cost in every preset", () => {
		for (const [name, preset] of Object.entries(STATUS_LINE_PRESETS)) {
			for (const group of [preset.leftSegments, preset.rightSegments]) {
				if (!group.includes("cost")) continue;
				expect(
					group.filter(segment => segment === "cache_ttl" || segment === "cost"),
					`${name}: ${group.join(", ")}`,
				).toEqual(["cache_ttl", "cost"]);
			}
		}
	});

	it("places cache_ttl immediately left of cost in custom defaults", () => {
		expect(CUSTOM_STATUS_LINE_DEFAULTS.right.filter(s => s === "cache_ttl" || s === "cost")).toEqual([
			"cache_ttl",
			"cost",
		]);
	});
});
