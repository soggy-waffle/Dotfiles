import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  pi.registerCommand("rename", {
    description: "Rename this session (shows in pi -r)",
    handler: async (args, ctx) => {
      const name = (args ?? "").trim();
      if (!name) {
        const current = pi.getSessionName();
        ctx.ui.notify(
          current ? `Name: ${current}` : "Usage: /rename <name>",
          current ? "info" : "warning",
        );
        return;
      }
      pi.setSessionName(name);
      ctx.ui.notify(`Renamed to "${name}"`, "info");
    },
  });
}
