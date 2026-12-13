import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

// ponytail: counts streamed chars, shows est. tok/s in footer. 4 chars = 1 tok.
export default function (pi: ExtensionAPI) {
  let ctx: ExtensionContext | undefined;
  let timer: ReturnType<typeof setInterval> | undefined;
  let samples: { t: number; n: number }[] = [];
  let totalChars = 0;
  let startTime = 0;
  let streaming = false;
  let lastDelta = 0;
  let lastPaint = 0;

  const KEY = "tps";

  function paint(now = Date.now()) {
    if (!ctx) return;
    if (now - lastPaint < 200 && streaming) return;
    lastPaint = now;
    const theme = ctx.ui.theme;
    if (!streaming) {
      if (totalChars > 0 && startTime > 0) {
        const secs = Math.max(0.1, (lastDelta - startTime) / 1000);
        const avg = totalChars / 4 / secs;
        ctx.ui.setStatus(KEY, theme.fg("dim", `⚡ ${avg.toFixed(1)} t/s avg`));
      } else {
        ctx.ui.setStatus(KEY, theme.fg("dim", "⚡ idle"));
      }
      return;
    }
    const windowMs = 2000;
    samples = samples.filter((s) => now - s.t < windowMs);
    const winChars = samples.reduce((a, s) => a + s.n, 0);
    const winSecs = Math.min(windowMs / 1000, Math.max(0.2, (now - startTime) / 1000));
    const tps = winChars / 4 / winSecs;
    const stalled = now - lastDelta;
    if (stalled > 2000) {
      ctx.ui.setStatus(KEY, theme.fg("warning", `⚡ ${tps.toFixed(1)} t/s · stall ${(stalled / 1000).toFixed(0)}s`));
    } else {
      ctx.ui.setStatus(KEY, theme.fg("dim", `⚡ ${tps.toFixed(1)} t/s`));
    }
  }

  pi.on("session_start", async (_e, c) => {
    ctx = c;
    if (ctx.mode !== "tui") return;
    ctx.ui.setStatus(KEY, ctx.ui.theme.fg("dim", "⚡ idle"));
    timer ??= setInterval(() => paint(), 500);
  });

  pi.on("session_shutdown", async () => {
    if (timer) clearInterval(timer);
    timer = undefined;
    ctx = undefined;
    samples = [];
  });

  pi.on("turn_start", async () => {
    totalChars = 0;
    samples = [];
    startTime = Date.now();
    lastDelta = startTime;
    streaming = true;
    paint(startTime);
  });

  pi.on("message_update", async (event) => {
    const ev = event.assistantMessageEvent as { type?: string; delta?: unknown };
    if (typeof ev.delta !== "string" || ev.delta.length === 0) return;
    // covers text_delta + thinking_delta (+ toolcall_delta): all signs of life
    if (ev.type !== "text_delta" && ev.type !== "thinking_delta" && ev.type !== "toolcall_delta") return;
    const now = Date.now();
    if (!streaming) {
      streaming = true;
      startTime ||= now;
    }
    totalChars += ev.delta.length;
    samples.push({ t: now, n: ev.delta.length });
    lastDelta = now;
    paint(now);
  });

  pi.on("turn_end", async () => {
    streaming = false;
    paint();
  });
}
