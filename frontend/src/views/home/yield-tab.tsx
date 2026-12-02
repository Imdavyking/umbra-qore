import React, { useEffect, useState } from "react";
import { toast } from "react-toastify";
import { formatUnits } from "viem";
import { FaSpinner } from "react-icons/fa";
import {
  RiPlantLine,
  RiCoinsLine,
  RiInformationLine,
  RiArrowDownLine,
} from "react-icons/ri";
import { poseidon2Hash } from "@zkpassport/poseidon2";
import { useZkVerifier } from "../../helpers/gen_proof";
import { proveNote } from "../../helpers/prove";
import { type NoteData } from "../../helpers/get_note";
import NoteLoader from "../../components/NoteLoader";
import { readUmbra, toBytes32 } from "../../qore/clients";
import { explainError } from "../../qore/errors";
import { usePqc } from "../../qore/pqc";
import { sendTx } from "../../qore/tx";
import { useWallet } from "../../qore/wallet";

type YieldState =
  | "idle"
  | "checking"
  | "not-earning"
  | "already-earning"
  | "start-done"
  | "stop-done";

const fmtBal = (v: bigint) => Number(formatUnits(v, 8)).toFixed(8) + " fBTC";

export default function YieldTab() {
  const { address, walletClient } = useWallet();
  const account = walletClient;
  const { signDigestFor } = usePqc();
  const { generateProof } = useZkVerifier();

  const [note, setNote] = useState<NoteData | null>(null);
  const [yieldState, setYieldState] = useState<YieldState>("idle");
  const [yieldBalance, setYieldBalance] = useState<string | null>(null);
  const [nullifierHash, setNullifierHash] = useState<string | null>(null);
  const [startLoading, setStartLoading] = useState(false);
  const [stopLoading, setStopLoading] = useState(false);

  // ── Check on-chain state whenever a note is loaded ─────────────────────
  const checkNote = async (n: NoteData) => {
    setYieldState("checking");
    setYieldBalance(null);
    setNullifierHash(null);
    try {
      const nhHex = toBytes32(poseidon2Hash([BigInt(n.nullifier)]));
      const [earning, balRaw] = await Promise.all([
        readUmbra<boolean>("isEarning", [nhHex]),
        readUmbra<bigint>("getYieldBalance", [nhHex]),
      ]);
      setNullifierHash(nhHex);
      setYieldBalance(earning ? fmtBal(balRaw) : null);
      setYieldState(earning ? "already-earning" : "not-earning");
    } catch {
      setYieldState("idle");
    }
  };

  const handleNote = (n: NoteData) => {
    setNote(n);
    checkNote(n);
  };

  // ── Poll balance every 15s while earning ──────────────────────────────
  useEffect(() => {
    const isEarning =
      yieldState === "already-earning" || yieldState === "start-done";
    if (!isEarning || !nullifierHash) return;
    const poll = async () => {
      try {
        setYieldBalance(fmtBal(await readUmbra<bigint>("getYieldBalance", [nullifierHash])));
      } catch { /* transient */ }
    };
    const id = setInterval(poll, 15000);
    return () => clearInterval(id);
  }, [yieldState, nullifierHash]);

  // ── Start earning ──────────────────────────────────────────────────────
  const handleStartEarning = async () => {
    if (!account || !note || !address) return;
    setStartLoading(true);
    const toastId = toast.loading("Building ZK proof…");
    try {
      const { proof, root, nullifierHash: nh } = await proveNote(note, address, generateProof, (m) =>
        toast.update(toastId, { render: m }),
      );
      toast.update(toastId, { render: "Signing with ML-DSA-87…" });
      const digest = await readUmbra<`0x${string}`>("startEarningDigest", [address, nh, address]);
      const pqSig = await signDigestFor(address, digest);

      toast.update(toastId, { render: "Depositing into the yield vault…" });
      await sendTx({
        walletClient: account,
        functionName: "startEarning",
        args: [proof, root, nh, address, pqSig],
      });

      setNullifierHash(nh);
      setYieldState("start-done");
      await checkNote(note);

      toast.update(toastId, {
        render: "Earning yield! Use 'Withdraw Yield' to stop.",
        isLoading: false,
        type: "success",
        autoClose: 6000,
      });
    } catch (err: any) {
      toast.update(toastId, {
        render: explainError(err), isLoading: false, type: "error", autoClose: 6000,
      });
    } finally {
      setStartLoading(false);
    }
  };

  // ── Stop earning ───────────────────────────────────────────────────────
  const handleStopEarning = async () => {
    if (!account || !address || !nullifierHash) return;
    setStopLoading(true);
    const toastId = toast.loading("Signing with ML-DSA-87…");
    try {
      const digest = await readUmbra<`0x${string}`>("stopEarningDigest", [address, nullifierHash]);
      const pqSig = await signDigestFor(address, digest);
      toast.update(toastId, { render: "Redeeming vault position…" });
      await sendTx({
        walletClient: account,
        functionName: "stopEarning",
        args: [nullifierHash, pqSig],
      });
      setYieldState("stop-done");
      setYieldBalance(null);
      toast.update(toastId, {
        render: "Yield withdrawn! fBTC + earnings sent to your wallet.",
        isLoading: false, type: "success", autoClose: 5000,
      });
    } catch (err: any) {
      toast.update(toastId, {
        render: explainError(err), isLoading: false, type: "error", autoClose: 6000,
      });
    } finally {
      setStopLoading(false);
    }
  };

  const isEarningState =
    yieldState === "already-earning" || yieldState === "start-done";
  const canStart = yieldState === "not-earning" && !!account && !startLoading;
  const canStop = isEarningState && !!account && !stopLoading;

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
      {/* Header */}
      <div style={{
        display: "flex", alignItems: "flex-start", gap: "0.75rem",
        background: "rgba(34,197,94,0.04)", border: "1px solid rgba(34,197,94,0.15)",
        borderRadius: 10, padding: "1rem 1.1rem",
      }}>
        <RiPlantLine size={16} color="#22c55e" style={{ flexShrink: 0, marginTop: 2 }} />
        <div style={{ fontSize: "0.68rem", color: "#555", lineHeight: 1.8 }}>
          Lend your deposited fBTC on{" "}
          <span style={{ color: "#22c55e" }}>the yield vault</span> and earn interest while
          you wait. When you're ready, withdraw your principal + yield directly
          from this tab.
        </div>
      </div>

      {/* How it works */}
      <div style={{
        background: "#111118", border: "1px solid #1e1e2e",
        borderRadius: 10, padding: "1.1rem 1.2rem",
        display: "flex", flexDirection: "column", gap: "0.7rem",
      }}>
        <div style={{
          color: "#3a3a4a", fontSize: "0.6rem",
          letterSpacing: "0.15em", textTransform: "uppercase",
        }}>
          How it works
        </div>
        <div style={{ display: "flex", flexDirection: "column", gap: "0.55rem" }}>
          <HowRow n="1" text="Load your note below" />
          <HowRow n="2" text="A ZK proof proves you own the deposit and locks your recipient address" />
          <HowRow n="3" text="Your fBTC moves into the yield vault's lending pool and earns interest" />
          <HowRow n="4" text='When ready, click "Withdraw Yield" — your wallet receives principal + all accrued yield' />
        </div>
        <div style={{
          background: "rgba(245,158,11,0.05)", border: "1px solid rgba(245,158,11,0.2)",
          borderRadius: 8, padding: "0.75rem 0.9rem",
          display: "flex", alignItems: "flex-start", gap: "0.6rem",
          marginTop: "0.25rem",
        }}>
          <RiInformationLine size={13} color="#f59e0b" style={{ flexShrink: 0, marginTop: 1 }} />
          <p style={{ color: "#a07820", fontSize: "0.63rem", lineHeight: 1.75, margin: 0 }}>
            <strong style={{ color: "#f59e0b" }}>Note:</strong> Starting yield
            earmarking spends your note's nullifier. You won't be able to use this
            note in the Withdraw or Swap tabs afterward — use{" "}
            <strong style={{ color: "#f59e0b" }}>Withdraw Yield</strong> here instead.
          </p>
        </div>
      </div>

      {/* Note loader — hidden once earning or done */}
      {!isEarningState && yieldState !== "stop-done" && (
        <NoteLoader onNote={handleNote} />
      )}

      {/* Status: checking */}
      {yieldState === "checking" && (
        <StatusBox color="#3a3a4a" border="#1e1e2e" bg="#111118">
          <FaSpinner size={13} style={{ animation: "spin 1s linear infinite", flexShrink: 0 }} />
          <span>Checking position on-chain…</span>
        </StatusBox>
      )}

      {/* Status: not earning */}
      {yieldState === "not-earning" && (
        <div style={{
          background: "#111118", border: "1px solid #1e1e2e",
          borderRadius: 10, padding: "1.1rem 1.2rem",
          display: "flex", flexDirection: "column", gap: "0.75rem",
        }}>
          <div style={{ display: "flex", alignItems: "center", gap: "0.6rem" }}>
            <RiInformationLine size={14} color="#555" />
            <span style={{ color: "#555", fontSize: "0.68rem" }}>
              This deposit is not yet earning yield.
            </span>
          </div>
          <div style={{
            background: "#0a0a0f", border: "1px solid #1e1e2e",
            borderRadius: 8, padding: "0.85rem",
            display: "flex", alignItems: "flex-start", gap: "0.6rem",
          }}>
            <RiCoinsLine size={13} color="#22c55e" style={{ flexShrink: 0, marginTop: 2 }} />
            <p style={{ color: "#3a3a4a", fontSize: "0.65rem", lineHeight: 1.75, margin: 0 }}>
              Longer deposits in the pool = stronger anonymity set. Earning yield
              while you wait is a{" "}
              <span style={{ color: "#22c55e" }}>privacy win and a financial win.</span>
            </p>
          </div>
        </div>
      )}

      {/* Status: earning — live balance + stop button */}
      {isEarningState && (
        <div style={{
          background: "rgba(34,197,94,0.04)",
          border: "1px solid rgba(34,197,94,0.25)",
          borderRadius: 10, padding: "1.25rem",
          display: "flex", flexDirection: "column", gap: "0.85rem",
        }}>
          <div style={{ display: "flex", alignItems: "center", gap: "0.65rem" }}>
            <div style={{
              width: 32, height: 32, borderRadius: "50%",
              background: "rgba(34,197,94,0.1)", border: "1px solid rgba(34,197,94,0.3)",
              display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0,
            }}>
              <RiPlantLine size={15} color="#22c55e" />
            </div>
            <div>
              <div style={{ color: "#22c55e", fontSize: "0.78rem", fontWeight: 700 }}>
                Earning yield with the yield vault
              </div>
              <div style={{ color: "#3a3a4a", fontSize: "0.6rem", marginTop: "0.1rem" }}>
                Interest accrues automatically · withdraw anytime below
              </div>
            </div>
          </div>

          <div style={{
            background: "#0a0a0f", border: "1px solid #1e1e2e",
            borderRadius: 8, padding: "1rem 1.25rem",
            display: "flex", justifyContent: "space-between", alignItems: "center",
          }}>
            <div>
              <div style={{
                color: "#3a3a4a", fontSize: "0.58rem",
                letterSpacing: "0.14em", textTransform: "uppercase", marginBottom: "0.3rem",
              }}>
                Current position value
              </div>
              <div style={{
                color: "#22c55e", fontSize: "1.1rem", fontWeight: 700,
                fontFamily: "'DM Mono', monospace",
              }}>
                {yieldBalance ?? (
                  <FaSpinner size={12} style={{ animation: "spin 1s linear infinite" }} />
                )}
              </div>
            </div>
            <div style={{ textAlign: "right" }}>
              <div style={{
                color: "#3a3a4a", fontSize: "0.58rem",
                letterSpacing: "0.14em", textTransform: "uppercase", marginBottom: "0.3rem",
              }}>
                Updates every
              </div>
              <div style={{ color: "#555", fontSize: "0.7rem" }}>15s</div>
            </div>
          </div>

          <div style={{
            background: "rgba(34,197,94,0.03)", border: "1px solid rgba(34,197,94,0.1)",
            borderRadius: 8, padding: "0.7rem 0.9rem",
            display: "flex", alignItems: "flex-start", gap: "0.5rem",
          }}>
            <RiInformationLine size={12} color="#22c55e" style={{ flexShrink: 0, marginTop: 1 }} />
            <p style={{ color: "#3a3a4a", fontSize: "0.62rem", margin: 0, lineHeight: 1.7 }}>
              Yield will be sent to the wallet that started earning. Click{" "}
              <strong style={{ color: "#22c55e" }}>Withdraw Yield</strong> below to
              redeem your the yield vault shares and receive fBTC + all accrued interest.
            </p>
          </div>

          <button
            onClick={handleStopEarning}
            disabled={!canStop}
            style={{
              width: "100%",
              background: canStop ? "rgba(34,197,94,0.12)" : "rgba(34,197,94,0.03)",
              color: canStop ? "#22c55e" : "#2a4a2a",
              border: `1px solid ${canStop ? "rgba(34,197,94,0.35)" : "rgba(34,197,94,0.1)"}`,
              borderRadius: 8, padding: "0.9rem",
              fontSize: "0.82rem", fontFamily: "'DM Mono', monospace",
              fontWeight: 900, letterSpacing: "0.08em",
              cursor: canStop ? "pointer" : "not-allowed",
              display: "flex", alignItems: "center",
              justifyContent: "center", gap: "0.5rem", transition: "all 0.2s",
            }}
          >
            {stopLoading
              ? <><FaSpinner size={13} style={{ animation: "spin 1s linear infinite" }} /> Redeeming shares…</>
              : <><RiArrowDownLine size={14} /> Withdraw Yield</>}
          </button>
        </div>
      )}

      {/* Status: withdrawn */}
      {yieldState === "stop-done" && (
        <div style={{
          background: "rgba(34,197,94,0.06)", border: "1px solid rgba(34,197,94,0.3)",
          borderRadius: 10, padding: "1.25rem",
          display: "flex", flexDirection: "column", gap: "0.5rem",
          alignItems: "center", textAlign: "center",
        }}>
          <RiPlantLine size={24} color="#22c55e" />
          <div style={{ color: "#22c55e", fontSize: "0.82rem", fontWeight: 700 }}>
            Yield withdrawn successfully
          </div>
          <div style={{ color: "#3a3a4a", fontSize: "0.65rem", lineHeight: 1.7 }}>
            Your fBTC + accrued interest has been sent to your wallet.
          </div>
        </div>
      )}

      {/* Start earning CTA */}
      {!isEarningState && yieldState !== "stop-done" && (
        <button
          onClick={handleStartEarning}
          disabled={!canStart}
          style={{
            width: "100%",
            background: canStart ? "rgba(34,197,94,0.12)" : "#111118",
            color: canStart ? "#22c55e" : "#2a2a3a",
            border: `1px solid ${canStart ? "rgba(34,197,94,0.35)" : "#1e1e2e"}`,
            borderRadius: 8, padding: "1rem",
            fontSize: "0.85rem", fontFamily: "'DM Mono', monospace",
            fontWeight: 900, letterSpacing: "0.08em",
            cursor: canStart ? "pointer" : "not-allowed",
            display: "flex", alignItems: "center",
            justifyContent: "center", gap: "0.5rem", transition: "all 0.2s",
          }}
        >
          {startLoading
            ? <><FaSpinner size={13} style={{ animation: "spin 1s linear infinite" }} /> Generating ZK proof…</>
            : <><RiPlantLine size={14} /> Start Earning with the yield vault</>}
        </button>
      )}

      {!account && (
        <p style={{ color: "#f59e0b", fontSize: "0.65rem", textAlign: "center", margin: 0 }}>
          Connect your wallet to start earning
        </p>
      )}
    </div>
  );
}

function HowRow({ n, text }: { n: string; text: string }) {
  return (
    <div style={{ display: "flex", alignItems: "flex-start", gap: "0.65rem" }}>
      <div style={{
        width: 20, height: 20, borderRadius: "50%",
        background: "#0a0a0f", border: "1px solid #1e1e2e",
        color: "#3a3a4a", fontSize: "0.58rem", fontWeight: 700,
        display: "flex", alignItems: "center", justifyContent: "center",
        flexShrink: 0, marginTop: 1,
      }}>
        {n}
      </div>
      <span style={{ color: "#555", fontSize: "0.67rem", lineHeight: 1.7 }}>{text}</span>
    </div>
  );
}

function StatusBox({
  color, border, bg, children,
}: {
  color: string; border: string; bg: string; children: React.ReactNode;
}) {
  return (
    <div style={{
      display: "flex", alignItems: "center", gap: "0.65rem",
      background: bg, border: `1px solid ${border}`,
      borderRadius: 8, padding: "0.85rem 1rem",
      color, fontSize: "0.68rem",
    }}>
      {children}
    </div>
  );
}