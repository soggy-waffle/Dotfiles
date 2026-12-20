import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { execFile } from "node:child_process";

// Send a desktop notification through D-Bus (Hokum on Wayland).
// This works inside tmux, where OSC notification sequences are blocked.
function notify(title: string, body: string): void {
  execFile(
    "gdbus",
    [
      "call",
      "--session",
      "--dest",
      "org.freedesktop.Notifications",
      "--object-path",
      "/org/freedesktop/Notifications",
      "--method",
      "org.freedesktop.Notifications.Notify",
      "--",
      "Pi",
      "0",
      "dialog-information",
      title,
      body,
      "[]",
      "{}",
      "-1",
    ],
    { timeout: 5000 },
    () => {},
  );
}

function firstPrompt(ctx: ExtensionContext): string | undefined {
  for (const entry of ctx.sessionManager.getBranch()) {
    if (entry.type !== "message" || entry.message.role !== "user") continue;
    const content = entry.message.content;
    const text = typeof content === "string" ? content : content.map((part) => (part.type === "text" ? part.text : "")).join(" ");
    const line = text.replace(/\s+/g, " ").trim();
    if (line) return line.length > 40 ? `${line.slice(0, 39)}…` : line;
  }
  return undefined;
}

export default function (pi: ExtensionAPI) {
  pi.on("agent_settled", async (event, ctx) => {
    if (ctx.mode !== "tui") return;
    if (event.aborted) return;
    notify(pi.getSessionName() ?? firstPrompt(ctx) ?? "Pi", "Ready for input");
  });
}
