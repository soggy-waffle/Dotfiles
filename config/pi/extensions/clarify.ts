import { uuidv7 } from "@earendil-works/pi-ai";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

const MARKER = /(?:^|\s)-clarify(?=\s|$|[.,;:!?…])/gi;
const USAGE = "Usage: /clarify <idea> | /clarify | add -clarify anywhere in the message";

const SYSTEM = `You rewrite rough, plain-language user prompts into clear, precise prompts for a coding agent.
Your job is terminology compression and clarity, not invention.
Rules:
1. Keep the user's intent exactly. Do not add features, constraints, stack choices, or preferences they did not state.
2. When a well-known technical term matches what the user described, use that term instead of the long description.
3. Prefer short, exact terms over long explanations. If a term is right, use it.
4. Preserve all concrete details: product names, file names, paths, numbers, constraints, UI copy, error text, and acceptance criteria.
5. Keep the rewrite as a ready-to-send user prompt. Do not wrap it in quotes. Do not add a preamble like "Here is the rewritten prompt".
6. Use the same language the user wrote in (English stays English, Italian stays Italian, etc.).
7. If the original is already precise, make only light cleanup. Do not invent jargon or force terms that do not fit.
8. Structure multi-part asks with short bullets or numbered steps when that makes the ask clearer.
9. Do not answer the request. Only rewrite the prompt.
10. Output only the rewritten prompt text.`;

function hasMarker(text: string): boolean {
  if (String(text ?? "").trim() === "-clarify") return true;
  MARKER.lastIndex = 0;
  return MARKER.test(String(text ?? ""));
}

function stripMarker(text: string): string {
  return String(text ?? "")
    .replace(MARKER, " ")
    .replace(/\s+([.,;:!?…])/g, "$1")
    .replace(/\s+/g, " ")
    .trim();
}

async function rewrite(raw: string, ctx: ExtensionContext): Promise<string | null> {
  const text = raw.trim();
  if (!text) {
    if (ctx.hasUI) ctx.ui.notify(USAGE, "warning");
    return null;
  }
  const model = ctx.model;
  if (!model) {
    if (ctx.hasUI) ctx.ui.notify("No session model. Select a model first.", "error");
    return null;
  }
  if (!ctx.modelRegistry.hasConfiguredAuth(model)) {
    if (ctx.hasUI) ctx.ui.notify(`No auth for ${model.provider}/${model.id}.`, "error");
    return null;
  }
  if (ctx.hasUI) ctx.ui.notify(`Clarifying with ${model.provider}/${model.id}...`, "info");
  const res = await ctx.modelRegistry.complete(
    model,
    {
      systemPrompt: SYSTEM,
      messages: [{ role: "user", content: [{ type: "text", text }], timestamp: Date.now() }],
    },
    { cacheRetention: "none", sessionId: uuidv7() },
  );
  const out = res.content
    .filter((c): c is { type: "text"; text: string } => c.type === "text")
    .map((c) => c.text)
    .join("\n")
    .trim();
  if (!out) throw new Error("Clarify returned empty text");
  return out;
}

async function toEditor(raw: string, ctx: ExtensionContext): Promise<void> {
  let out: string | null;
  try {
    out = await rewrite(raw, ctx);
  } catch (e) {
    if (ctx.hasUI) ctx.ui.notify(e instanceof Error ? e.message : String(e), "error");
    return;
  }
  if (!out) return;
  // ponytail: setEditorText is the replace step, notify is optional
  if (typeof (ctx.ui as { setEditorText?: unknown }).setEditorText === "function") {
    (ctx.ui as { setEditorText: (t: string) => void }).setEditorText(out);
    ctx.ui.notify("Rewrite ready. Edit if needed, then send.", "info");
  } else {
    ctx.ui.notify(out, "info");
  }
}

export default function (pi: ExtensionAPI) {
  pi.registerCommand("clarify", {
    description: "Rewrite a rough idea into a precise prompt (result goes in the editor)",
    handler: async (args, ctx) => {
      const fromArgs = (args ?? "").trim();
      const fromEditor =
        typeof ctx.ui.getEditorText === "function" ? ctx.ui.getEditorText().trim() : "";
      const source = fromArgs || fromEditor;
      if (!source) {
        ctx.ui.notify(USAGE, "warning");
        return;
      }
      await toEditor(source, ctx);
    },
  });

  pi.on("input", async (event, ctx) => {
    if (event.source === "extension") return { action: "continue" };
    if (!hasMarker(event.text)) return { action: "continue" };
    const rough = stripMarker(event.text);
    if (!rough) {
      if (ctx.hasUI) ctx.ui.notify(USAGE, "warning");
      return { action: "handled" };
    }
    await toEditor(rough, ctx);
    return { action: "handled" };
  });
}
