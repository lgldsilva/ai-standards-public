// /undo — desfaz último turno da conversa (turn) ou mudanças de arquivo (files)
// Uso:
//   /undo                 -> abre um menu
//   /undo turn [N]        -> reverte os últimos N turnos da conversa (default 1)
//   /undo files [all]     -> git restore das mudanças não commitadas (all = + git clean -fd)
//
// Observação: o undo de "turn" usa ctx.navigateTree() e NÃO desfecha edições de
// arquivo. Combine com "/undo files" quando precisar reverter o código também.

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { execFileSync } from "node:child_process";

export default function (pi: ExtensionAPI) {
  pi.registerCommand("undo", {
    description:
      "Desfazer: 'turn' (volta a conversa) ou 'files' (git restore). Sem args abre menu.",
    handler: async (args, ctx) => {
      await ctx.waitForIdle();
      const parts = String(args ?? "")
        .trim()
        .toLowerCase()
        .split(/\s+/)
        .filter(Boolean);

      let mode: "turn" | "files" | null = null;
      if (parts[0] === "turn" || parts[0] === "t") mode = "turn";
      else if (
        parts[0] === "files" ||
        parts[0] === "file" ||
        parts[0] === "f"
      )
        mode = "files";

      if (!mode) {
        const labels = [
          "turn   — reverter último turno da conversa (não mexe em arquivos)",
          "files  — reverter mudanças de arquivo via git restore",
        ];
        const choice = await ctx.ui.select("O que desfazer?", labels);
        if (choice === undefined) return; // cancelado / timeout
        mode = choice.startsWith("turn") ? "turn" : "files";
      }

      if (mode === "turn") await undoTurn(ctx, parts);
      else await undoFiles(ctx, parts);
    },
  });

  // ---- undo de conversa: volta a árvore da sessão ao ponto anterior ----
  async function undoTurn(ctx: any, parts: string[]) {
    const entries: any[] = ctx.sessionManager.getEntries();
    const userMsgs = entries.filter(
      (e) => e?.type === "message" && e?.message?.role === "user",
    );
    if (userMsgs.length === 0) {
      ctx.ui.notify("Nada para desfazer.", "info");
      return;
    }

    const n = Math.max(1, parseInt(parts[1] || "1", 10) || 1);
    if (userMsgs.length <= n) {
      ctx.ui.notify(
        `Só há ${userMsgs.length} turno(s) aqui. Para zerar, use /new.`,
        "warn",
      );
      return;
    }

    const targetUser = userMsgs[userMsgs.length - n];
    const targetId: string | undefined = targetUser?.parentId;
    if (!targetId || !entries.some((e) => e?.id === targetId)) {
      ctx.ui.notify("Ponto de retorno inválido na árvore da sessão.", "error");
      return;
    }

    const ok = await ctx.ui.confirm(
      n === 1 ? "Reverter o último turno?" : `Reverter os últimos ${n} turnos?`,
      "Volta a sessão ao ponto anterior. As edições de arquivo NÃO são desfeitas.",
    );
    if (!ok) return;

    try {
      const result = await ctx.navigateTree(targetId, { summarize: false });
      if (result?.cancelled) ctx.ui.notify("Cancelado.", "info");
      else ctx.ui.notify("Turno(s) revertido(s).", "info");
    } catch (e) {
      ctx.ui.notify("Falha ao reverter: " + (e as Error).message, "error");
    }
  }

  // ---- undo de arquivos: git restore (rastreados) + opcional git clean ----
  async function undoFiles(ctx: any, parts: string[]) {
    const cwd: string = ctx.cwd;
    const all = parts.includes("all");

    try {
      execFileSync("git", ["rev-parse", "--is-inside-work-tree"], {
        cwd,
        stdio: "ignore",
      });
    } catch {
      ctx.ui.notify(`"${cwd}" não é um repositório git.`, "error");
      return;
    }

    const ok = await ctx.ui.confirm(
      "Reverter mudanças de arquivo?",
      all
        ? "git restore --staged . && git restore . && git clean -fd  (inclui arquivos novos)"
        : "git restore --staged . && git restore .  (só arquivos rastreados)",
    );
    if (!ok) return;

    try {
      // git via array de args (sem shell) — o Mimosa nega execSync com string
      execFileSync("git", ["restore", "--staged", "."], { cwd, stdio: "pipe" });
      execFileSync("git", ["restore", "."], { cwd, stdio: "pipe" });
      if (all) {
        execFileSync("git", ["clean", "-fd"], { cwd, stdio: "pipe" });
      }
      ctx.ui.notify("Mudanças de arquivo revertidas.", "info");
    } catch (e) {
      ctx.ui.notify("git falhou: " + (e as Error).message, "error");
    }
  }
}
