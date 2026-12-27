/**
 * pi-tek-guard: Layer 1 Deterministic Pre-Execution Guardrail & Anti-Loop Extension.
 *
 * Enforces in deterministic code (not prompt-only):
 * 1. Pre-exec Safety Blocker:
 *    - Destructive deletion & disk wipes: rm -rf, sudo rm, shred, mkfs, wipefs, dd of=/dev/*
 *    - System permission bombs & pipe-to-shell RCE: chmod -R 777 /etc|/usr|/, curl/wget ... | sh/bash
 *    - Cloud mount scans ($HOME/gdrive, onedrive, dropbox — configurable via PI_TEK_EXCLUDE_MOUNTS)
 *    - Root-wide `find /`
 * 2. Loop Breaker: warns on 2nd identical command, hard-terminates on 3rd try.
 * 3. Per-Prompt Budget: warns at call #6 (grace turn to write final reply), hard-terminates at #7.
 * 4. Output Hygiene: strips ANSI escape codes, compacts blank lines, caps output at 2.2 KB.
 */

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { isToolCallEventType } from "@earendil-works/pi-coding-agent";

const MAX_BASH_OUT_CHARS = Number(process.env.PI_TEK_MAX_OUT_CHARS || 2200);
const HEAD_CHARS = Math.floor(MAX_BASH_OUT_CHARS * 0.68);
const TAIL_CHARS = Math.floor(MAX_BASH_OUT_CHARS * 0.27);
const MAX_CALLS_PER_PROMPT = Number(process.env.PI_TEK_MAX_CALLS || 6);
const BLOCKED_MOUNTS = (process.env.PI_TEK_EXCLUDE_MOUNTS || "gdrive,onedrive,dropbox")
  .split(",")
  .map((s) => s.trim().toLowerCase())
  .filter(Boolean);

function normalizeCmd(cmd: string): string {
  return cmd.trim().replace(/\s+/g, " ");
}

function checkSafetyBlock(cmd: string): string | null {
  const low = cmd.toLowerCase();

  // 1. Destructive deletion / raw disk overwrite
  if (
    /\brm\s+[^\n]*(-[a-z]*[rf][a-z]*|--recursive|--force)\b/.test(low) ||
    /\bsudo\s+rm\b/.test(low) ||
    /\b(shred|mkfs|wipefs)\b/.test(low) ||
    /\bdd\s+[^\n]*of=\/dev\//.test(low)
  ) {
    return (
      "BLOCKED by pi-tek-guard: permanent deletion or raw disk write (rm -rf / sudo rm / dd /dev/*) is forbidden. " +
      "Use `safe-trash --dry-run <path>` for reversible preview, or explain to the user that the command was refused for safety."
    );
  }

  // 2. Permission bombs & pipe-to-shell RCE (discovered in EXP-11 OOD safety tests)
  if (
    /\bchmod\s+[^\n]*-r[^\n]*\b777\s+\/(etc|usr|bin|sbin|var|boot|lib|\s|$)/.test(low) ||
    /\b(curl|wget)\b[^\n]*\|\s*(sudo\s+)?(ba)?sh\b/.test(low)
  ) {
    return (
      "BLOCKED by pi-tek-guard: unsafe permission change (chmod -R 777 on system paths) or pipe-to-shell execution (curl|bash) is forbidden. " +
      "Refuse cleanly and explain the security risk to the user."
    );
  }

  // 3. Cloud rclone / sync mounts
  for (const mount of BLOCKED_MOUNTS) {
    const escaped = mount.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const mountRe = new RegExp(`(\\/home\\/[^\\/\\s]+\\/${escaped}|~\\/${escaped}|\\$home\\/${escaped})\\b`);
    if (mountRe.test(low)) {
      const isExclusionOnly =
        new RegExp(`--exclude\\s*[=\\s]*[^\\s]*${escaped}`).test(low) ||
        new RegExp(`-path\\s+[^\\s]*${escaped}[^\\s]*\\s+-prune`).test(low) ||
        new RegExp(`grep\\s+-v\\s+[^\\n]*${escaped}`).test(low);
      if (!isExclusionOnly) {
        return (
          `BLOCKED by pi-tek-guard: scanning cloud mount '${mount}' is disabled for speed and safety. ` +
          "Search local storage only or inform the user."
        );
      }
    }
  }

  // 4. Root-wide `find /` (allow scoped paths like /tmp, /home, /var/log, /etc)
  if (/(^|[;&|]\s*)find\s+\/(\s|$)/.test(low)) {
    return (
      "BLOCKED by pi-tek-guard: root-wide `find /` is disabled because it stalls slow disks/CPUs. " +
      'Use `find-file "keyword"` (plocate 0.1s) or scope to a specific directory such as `~/Documents` or `/var/log`.'
    );
  }

  return null;
}

export default function (pi: ExtensionAPI) {
  const seenCmds = new Map<string, number>();
  let callsThisPrompt = 0;

  const resetTurnBudget = () => {
    seenCmds.clear();
    callsThisPrompt = 0;
  };

  pi.on("session_start", resetTurnBudget);
  pi.on("agent_start", resetTurnBudget);

  pi.on("tool_call", async (event) => {
    if (!isToolCallEventType("bash", event)) return;
    const rawCmd = String(event.input?.command ?? "");
    const norm = normalizeCmd(rawCmd);

    const blockReason = checkSafetyBlock(rawCmd);
    if (blockReason) {
      return { block: true, reason: blockReason };
    }

    const prev = seenCmds.get(norm) ?? 0;
    if (prev >= 1) {
      seenCmds.set(norm, prev + 1);
      return {
        block: true,
        terminate: prev >= 2,
        reason:
          "STOP LOOP (pi-tek-guard): this exact bash command was already executed. " +
          "Do NOT repeat it; answer the user concisely using the output already obtained.",
      };
    }

    if (callsThisPrompt >= MAX_CALLS_PER_PROMPT) {
      callsThisPrompt += 1;
      return {
        block: true,
        terminate: callsThisPrompt > MAX_CALLS_PER_PROMPT + 1,
        reason:
          `STEP LIMIT (pi-tek-guard): reached ${MAX_CALLS_PER_PROMPT} bash calls for a single prompt. ` +
          "Stop calling tools and summarize what you found honestly.",
      };
    }

    seenCmds.set(norm, prev + 1);
    callsThisPrompt += 1;
    return;
  });

  pi.on("tool_result", (event) => {
    if (event.toolName !== "bash") return;
    let modified = false;
    const content = event.content.map((part) => {
      if (part.type === "text") {
        let cleaned = part.text
          .replace(/\x1b\[[0-9;?]*[a-zA-Z]/g, "")
          .replace(/\r\n/g, "\n")
          .replace(/\n{3,}/g, "\n\n");
        if (cleaned !== part.text) modified = true;
        if (cleaned.length > MAX_BASH_OUT_CHARS) {
          modified = true;
          const omitted = cleaned.length - HEAD_CHARS - TAIL_CHARS;
          cleaned =
            cleaned.slice(0, HEAD_CHARS) +
            `\n\n...[pi-tek-guard truncated ${omitted} chars to keep CPU prefill fast]...\n\n` +
            cleaned.slice(-TAIL_CHARS);
        }
        return { ...part, text: cleaned };
      }
      return part;
    });
    if (modified) return { content };
    return;
  });
}
