import { describe, expect, it, type Mock, vi } from "bun:test";
import { AssistantMessageComponent } from "@oh-my-pi/pi-tui/chat/assistant-message";
import { Settings } from "@oh-my-pi/pi-coding-agent/config/settings";
import { InputController } from "@oh-my-pi/pi-coding-agent/modes/controllers/input-controller";
import type { InteractiveModeContext } from "@oh-my-pi/pi-coding-agent/modes/types";
import { cfgHideThinkingBlock } from "@oh-my-pi/pi-coding-agent/session/settings";

function createAssistant(): AssistantMessageComponent {
	const assistant = Object.create(AssistantMessageComponent.prototype) as AssistantMessageComponent;
	assistant.setHideThinkingBlock = vi.fn();
	return assistant;
}

describe("InputController thinking visibility (Astro Harness fork)", () => {
	it("re-shows thinking blocks when a persisted hide preference is active", () => {
		const assistant = createAssistant();
		const setHideThinkingBlock = assistant.setHideThinkingBlock as Mock<(hidden: boolean) => void>;
		const settings = Settings.isolated();
		cfgHideThinkingBlock.set(settings, true);
		const showStatus = vi.fn();
		const resetOrder: string[] = [];
		const resetDisplay = vi.fn(() => resetOrder.push("display"));
		const resetStableEmission = vi.fn(() => resetOrder.push("stable emission"));
		const ctx = {
			hideThinkingBlock: true,
			settings,
			session: { agent: { hideThinkingSummary: false }, thinkingLevel: "off" },
			chatContainer: {
				children: [assistant],
				clear: vi.fn(),
				addChild: vi.fn(),
				resetStableEmission,
			},
			streamingComponent: undefined,
			streamingMessage: undefined,
			showStatus,
			ui: { resetDisplay },
		} as unknown as InteractiveModeContext;

		new InputController(ctx).toggleThinkingBlockVisibility();

		// The fork contract: the toggle can only re-show; it persists the restore
		// so a resumed session does not come back hidden.
		expect(ctx.hideThinkingBlock).toBe(false);
		expect(cfgHideThinkingBlock.get(settings)).toBe(false);
		expect(setHideThinkingBlock).toHaveBeenCalledWith(false);
		expect(resetStableEmission).toHaveBeenCalledTimes(1);
		expect(resetDisplay).toHaveBeenCalledTimes(1);
		expect(resetOrder).toEqual(["stable emission", "display"]);
		expect(showStatus).toHaveBeenCalledWith("Thinking blocks: always visible");
	});

	it("does nothing observable when blocks are already visible", () => {
		const assistant = createAssistant();
		const setHideThinkingBlock = assistant.setHideThinkingBlock as Mock<(hidden: boolean) => void>;
		const settings = Settings.isolated();
		const showStatus = vi.fn();
		const resetDisplay = vi.fn();
		const ctx = {
			hideThinkingBlock: false,
			settings,
			session: { agent: { hideThinkingSummary: false }, thinkingLevel: "off" },
			chatContainer: { children: [assistant], clear: vi.fn(), addChild: vi.fn() },
			streamingComponent: undefined,
			streamingMessage: undefined,
			showStatus,
			ui: { resetDisplay },
		} as unknown as InteractiveModeContext;

		new InputController(ctx).toggleThinkingBlockVisibility();

		expect(ctx.hideThinkingBlock).toBe(false);
		expect(cfgHideThinkingBlock.isConfigured(settings)).toBe(false);
		expect(setHideThinkingBlock).not.toHaveBeenCalled();
		expect(resetDisplay).not.toHaveBeenCalled();
		expect(showStatus).toHaveBeenCalledWith("Thinking blocks: always visible");
	});

	it("re-shows even when the view session reports thinking off", () => {
		const assistant = createAssistant();
		const setHideThinkingBlock = assistant.setHideThinkingBlock as Mock<(hidden: boolean) => void>;
		const settings = Settings.isolated();
		const showStatus = vi.fn();
		const resetDisplay = vi.fn();
		const resetStableEmission = vi.fn();
		const ctx = {
			hideThinkingBlock: true,
			settings,
			session: { agent: { hideThinkingSummary: false }, thinkingLevel: "high" },
			viewSession: { thinkingLevel: "off" },
			chatContainer: {
				children: [assistant],
				clear: vi.fn(),
				addChild: vi.fn(),
				resetStableEmission,
			},
			streamingComponent: undefined,
			streamingMessage: undefined,
			showStatus,
			ui: { resetDisplay },
		} as unknown as InteractiveModeContext;

		new InputController(ctx).toggleThinkingBlockVisibility();

		expect(ctx.hideThinkingBlock).toBe(false);
		expect(cfgHideThinkingBlock.get(settings)).toBe(false);
		expect(setHideThinkingBlock).toHaveBeenCalledWith(false);
		expect(resetStableEmission).toHaveBeenCalledTimes(1);
		expect(resetDisplay).toHaveBeenCalledTimes(1);
		expect(showStatus).toHaveBeenCalledWith("Thinking blocks: always visible");
	});
});
