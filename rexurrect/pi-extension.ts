// Reports this Rex block's pi session file to rexurrect, so a restore can
// resume it with `pi --session <path>`.
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const REXURRECT = join(homedir(), ".cargo/bin/rexurrect");

export default function (pi: any) {
  if (!process.env.REX_BLOCK || !existsSync(REXURRECT)) {
    return;
  }

  let reported: string | undefined;

  const report = (_event: unknown, ctx: any) => {
    const file = ctx.sessionManager.getSessionFile();
    if (!file || file === reported || !existsSync(file)) {
      return;
    }
    reported = file;
    spawn(REXURRECT, ["report", "pi", file], { stdio: "ignore", detached: true }).unref();
  };

  pi.on("session_start", report);
  pi.on("turn_end", report);
}
