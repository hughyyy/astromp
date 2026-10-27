import { APP_UI_NAME, getActiveProfile } from "@oh-my-pi/pi-utils";

/**
 * Build the shell command that resumes a session by id.
 *
 * Sessions launched under a named profile are stored in that profile's agent
 * directory (`~/.omp/profiles/<name>/agent`), so a bare `--resume <id>` run
 * without the profile looks in the default directory and fails with
 * `Session "<id>" not found`. When a profile is active, prefix `--profile
 * <name>` so the emitted hint is a command the user can paste verbatim
 * (issue #9018). Profile names are validated against a strict charset
 * (`normalizeProfileName`), so no shell quoting is required.
 *
 * The command uses `APP_UI_NAME` (the in-app name users see, "astromp"), not
 * `APP_NAME` (the on-disk/update identity, "omp").
 */
export function resumeCommand(sessionId: string): string {
	const profile = getActiveProfile();
	const profileFlag = profile ? `--profile ${profile} ` : "";
	return `${APP_UI_NAME} ${profileFlag}--resume ${sessionId}`;
}
