import { decodeEvmError, classifyEvmWindowRejection } from "@qorechain/evm";
import { UMBRA_ABI, ERROR_TEXT } from "./abi";

/** Turn any viem / wallet / SDK error into one readable line. */
export function explainError(err: unknown): string {
  const e = err as any;
  if (e?.code === 4001 || /user rejected|user denied/i.test(e?.message ?? "")) return "Request rejected in wallet.";

  try {
    const why = classifyEvmWindowRejection(err);
    if (why === "no-pqc-key")
      return "Your account has no registered ML-DSA-87 key — open the Setup tab and register one.";
    if (why === "no-window")
      return "No live EVM authorisation window — open one in the Setup tab.";
    if (why === "exhausted")
      return "Your EVM window is exhausted (txs or value) — open a new one in the Setup tab.";
  } catch { /* not a window rejection */ }

  try {
    const d = decodeEvmError(err, UMBRA_ABI as any);
    if (d.errorName && ERROR_TEXT[d.errorName]) return ERROR_TEXT[d.errorName];
    if (d.kind !== "unknown" && d.message) return d.message;
  } catch { /* fall through */ }

  return e?.shortMessage ?? e?.reason ?? e?.message ?? String(err);
}
