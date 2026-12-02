import React, { useState, useCallback } from "react";
import { toast } from "react-toastify";
import { formatUnits, isAddress, type Address } from "viem";
import { sha256 } from "@noble/hashes/sha2.js";
import { FaSpinner, FaDownload } from "react-icons/fa";
import { RiShieldKeyholeFill, RiTimeLine } from "react-icons/ri";
import { useZkVerifier } from "../../helpers/gen_proof";
import { proveNote } from "../../helpers/prove";
import { btnPrimary, btnGhost, inputStyle } from "./shared";
import { type NoteData } from "../../helpers/get_note";
import NoteLoader from "../../components/NoteLoader";
import { BTC_DENOMINATION } from "../../qore/config";
import { publicClient, readUmbra } from "../../qore/clients";
import { explainError } from "../../qore/errors";
import { randomBytes32Hex } from "../../qore/format";
import { usePoll } from "../../qore/hooks";
import { usePqc } from "../../qore/pqc";
import { sendTx } from "../../qore/tx";
import { useWallet } from "../../qore/wallet";

interface PostOrderPanelProps {
  onOrderPosted?: (orderId: string) => void;
}

const SLIPPAGE_PRESETS = [
  { label: "0.1%", bps: 10 },
  { label: "0.5%", bps: 50 },
  { label: "1%",   bps: 100 },
  { label: "2%",   bps: 200 },
  { label: "5%",   bps: 500 },
];

const EXPIRY_PRESETS = [
  { label: "2h",  secs: 7200 },
  { label: "6h",  secs: 21600 },
  { label: "12h", secs: 43200 },
  { label: "24h", secs: 86400 },
];

export default function PostOrderPanel({ onOrderPosted }: PostOrderPanelProps) {
  const { address, walletClient } = useWallet();
  const account = walletClient;
  const { signDigestFor } = usePqc();
  const { generateProof } = useZkVerifier();

  const [note, setNote] = useState<NoteData | null>(null);
  const [fethDestination, setFethDestination] = useState("");
  const [slippageBps, setSlippageBps] = useState(100);
  const [customSlippage, setCustomSlippage] = useState("");
  const [expirySeconds, setExpirySeconds] = useState(21600);
  const [swapSecret, setSwapSecret] = useState("");
  const [swapHashlock, setSwapHashlock] = useState("");
  const [secretReady, setSecretReady] = useState(false);
  const [loading, setLoading] = useState(false);
  const [posted, setPosted] = useState(false);
  const [orderId, setOrderId] = useState("");

  const { data: quotedFethRaw } = usePoll(() => readUmbra<bigint>("getQuotedFETHAmount"), [], 30000);
  const quotedFeth = quotedFethRaw != null
    ? `${Number(formatUnits(quotedFethRaw, 18)).toLocaleString(undefined, { maximumFractionDigits: 8 })} FETH`
    : "—";
  const denomDisplay = `${(Number(BTC_DENOMINATION) / 1e8).toLocaleString(undefined, { maximumFractionDigits: 8 })} fBTC`;

  const generateSwapSecret = useCallback(() => {
    // bytes32 secret; hashlock = sha256(secret) — identical to the contract's `hashSecret`
    const s = randomBytes32Hex();
    const bytes = Uint8Array.from(s.slice(2).match(/../g)!.map((h) => parseInt(h, 16)));
    const hl = "0x" + Array.from(sha256(bytes)).map((b) => b.toString(16).padStart(2, "0")).join("");
    setSwapSecret(s);
    setSwapHashlock(hl);
    setSecretReady(true);
  }, []);

  const downloadSwapNote = useCallback(() => {
    const data = JSON.stringify(
      { swapSecret, swapHashlock, orderId, role: "alice-fbtc-seller" },
      null, 2,
    );
    const blob = new Blob([data], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `umbra-swap-secret-${Date.now()}.json`;
    a.click();
    URL.revokeObjectURL(url);
    toast.success("Swap secret saved — you need it to claim the FETH!");
  }, [swapSecret, swapHashlock, orderId]);

  const handlePost = async () => {
    if (!account || !address) return toast.error("Connect your wallet.");
    if (!note) return toast.error("Load your deposit note.");
    if (!isAddress(fethDestination.trim())) return toast.error("Enter a valid FETH destination address.");
    if (!secretReady) return toast.error("Generate your swap secret first.");
    const dest = fethDestination.trim() as Address;
    const slippage = BigInt(customSlippage ? parseInt(customSlippage) : slippageBps);
    if (slippage < 10n || slippage > 1000n) return toast.error("Slippage must be 10–1000 bps.");

    setLoading(true);
    const toastId = toast.loading("Preparing ZK proof…");
    try {
      const { proof, root, nullifierHash } = await proveNote(note, dest, generateProof, (m) =>
        toast.update(toastId, { render: m }),
      );

      // use chain time, not the browser clock
      const block = await publicClient.getBlock();
      const expiry = block.timestamp + BigInt(expirySeconds);

      toast.update(toastId, { render: "Signing order with ML-DSA-87…" });
      const digest = await readUmbra<`0x${string}`>("orderDigest", [
        address, nullifierHash, dest, swapHashlock, expiry, slippage,
      ]);
      const pqSig = await signDigestFor(dest, digest);

      toast.update(toastId, { render: "Submitting order…" });
      await sendTx({
        walletClient: account,
        functionName: "postFbtcOrder",
        args: [proof, root, nullifierHash, dest, swapHashlock, expiry, slippage, pqSig],
      });

      toast.dismiss(toastId);
      toast.success("Order posted! Bob can fill it from the Swap → Fill tab.");
      setOrderId(nullifierHash);
      setPosted(true);
      onOrderPosted?.(nullifierHash);
    } catch (err: any) {
      toast.dismiss(toastId);
      toast.error(explainError(err));
    } finally {
      setLoading(false);
    }
  };

  const effectiveSlippage = customSlippage ? parseInt(customSlippage) : slippageBps;
  const isValid = !!note && isAddress(fethDestination.trim()) && secretReady && !!address;

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
      {/* Header */}
      <div style={infoBox}>
        <RiShieldKeyholeFill size={14} color="#ffc800" style={{ flexShrink: 0, marginTop: 2 }} />
        <div style={{ fontSize: "0.68rem", color: "#555", lineHeight: 1.8 }}>
          Post an open order: lock your fBTC anonymously. Bob fills by sending
          FETH. You reveal the secret to claim FETH — Bob sees it and takes the fBTC.
          <span style={{ color: "#ffc800", display: "block", marginTop: "0.3rem" }}>
            Hash Time-Lock Contract (HTLC) — trustless, atomic swap.
          </span>
        </div>
      </div>

      {/* Rate preview */}
      <div style={rateBox}>
        <div>
          <div style={labelStyle}>You give</div>
          <div style={{ color: "#fff", fontSize: "1.1rem", fontWeight: 900 }}>{denomDisplay}</div>
        </div>
        <div style={{ color: "#3a3a4a", fontSize: "1.5rem" }}>→</div>
        <div style={{ textAlign: "right" }}>
          <div style={labelStyle}>Quoted FETH</div>
          <div style={{ color: "#ffc800", fontSize: "1.1rem", fontWeight: 900 }}>{quotedFeth}</div>
        </div>
      </div>

      {/* Step 1: Deposit note via NoteLoader */}
      <Section title="1. Your deposit note (ZK proof source)">
        <NoteLoader onNote={(n) => setNote(n)} />
        {note && (
          <div style={{
            background: "rgba(34,197,94,0.04)",
            border: "1px solid rgba(34,197,94,0.2)",
            borderRadius: 8, padding: "0.65rem 1rem",
            display: "flex", alignItems: "center",
            justifyContent: "space-between", gap: "0.75rem",
            marginTop: "0.25rem",
          }}>
            <div style={{ display: "flex", alignItems: "center", gap: "0.5rem" }}>
              <div style={{
                width: 7, height: 7, borderRadius: "50%",
                background: "#22c55e", flexShrink: 0,
              }} />
              <span style={{ color: "#22c55e", fontSize: "0.68rem", fontWeight: 700 }}>
                Note loaded
              </span>
              <span style={{
                color: "#3a3a4a", fontSize: "0.62rem",
                fontFamily: "'DM Mono', monospace",
              }}>
                {note.commitment.slice(0, 14)}…
              </span>
            </div>
            <button
              type="button"
              onClick={() => setNote(null)}
              style={{
                background: "transparent", border: "none",
                color: "#3a3a4a", fontSize: "0.62rem",
                cursor: "pointer", padding: 0,
              }}
            >
              ✕ Clear
            </button>
          </div>
        )}
      </Section>

      {/* Step 2: Swap secret */}
      <Section title="2. Swap secret (hashlock)">
        {!secretReady ? (
          <button onClick={generateSwapSecret} style={btnPrimary(true)}>
            Generate Swap Secret
          </button>
        ) : (
          <>
            <div style={secretBox}>
              <Row label="secret"   value={swapSecret.slice(0, 20) + "…"}   highlight={false} />
              <Row label="hashlock" value={swapHashlock.slice(0, 20) + "…"} highlight />
            </div>
            <button onClick={downloadSwapNote} style={btnGhost}>
              <FaDownload size={11} /> Save swap-secret.json (needed to claim FETH)
            </button>
            <p style={{ color: "#f59e0b", fontSize: "0.64rem", margin: 0, lineHeight: 1.6 }}>
              ⚠ Share only the <b>hashlock</b> with Bob. Keep the secret private
              until you're ready to claim FETH.
            </p>
          </>
        )}
      </Section>

      {/* Step 3: FETH destination */}
      <Section title="3. Your FETH destination">
        <input
          value={fethDestination}
          onChange={(e) => setFethDestination(e.target.value)}
          placeholder="0x… (fresh wallet for privacy)"
          style={inputStyle}
        />
        {address && !fethDestination && (
          <button
            onClick={() => setFethDestination(address!)}
            style={{ ...btnGhost, marginTop: 0 }}
          >
            Use connected wallet
          </button>
        )}
      </Section>

      {/* Step 4: Slippage */}
      <Section title="4. Slippage tolerance">
        <div style={{ display: "flex", gap: "0.5rem", flexWrap: "wrap" }}>
          {SLIPPAGE_PRESETS.map(({ label, bps }) => (
            <button
              key={bps}
              onClick={() => { setSlippageBps(bps); setCustomSlippage(""); }}
              style={chipStyle(effectiveSlippage === bps && !customSlippage)}
            >
              {label}
            </button>
          ))}
          <input
            value={customSlippage}
            onChange={(e) => setCustomSlippage(e.target.value)}
            placeholder="Custom bps"
            style={{ ...inputStyle, width: 100, padding: "0.45rem 0.7rem", fontSize: "0.72rem" }}
          />
        </div>
        <p style={{ color: "#3a3a4a", fontSize: "0.62rem", margin: 0 }}>
          {effectiveSlippage} bps = {(effectiveSlippage / 100).toFixed(1)}% max price drop accepted
        </p>
      </Section>

      {/* Step 5: Expiry */}
      <Section title="5. Order expiry">
        <div style={{ display: "flex", gap: "0.5rem" }}>
          {EXPIRY_PRESETS.map(({ label, secs }) => (
            <button
              key={secs}
              onClick={() => setExpirySeconds(secs)}
              style={chipStyle(expirySeconds === secs)}
            >
              {label}
            </button>
          ))}
        </div>
        <p style={{ color: "#3a3a4a", fontSize: "0.62rem", margin: 0 }}>
          <RiTimeLine style={{ verticalAlign: "middle" }} /> Expires in{" "}
          {expirySeconds / 3600}h · Rate quote valid 1h
        </p>
      </Section>

      {posted ? (
        <div style={{
          ...infoBox,
          background: "rgba(255,200,0,0.06)",
          borderColor: "rgba(255,200,0,0.25)",
          padding: "1.5rem",
        }}>
          <RiShieldKeyholeFill size={22} color="#ffc800" />
          <div>
            <div style={{ color: "#ffc800", fontWeight: 900, fontSize: "0.9rem" }}>
              Order posted!
            </div>
            <div style={{ color: "#555", fontSize: "0.68rem", marginTop: "0.3rem", lineHeight: 1.7 }}>
              Share your hashlock with Bob. Once he fills it, reveal your secret
              via "Manage Orders" to claim FETH.
            </div>
            <div style={{
              color: "#3a3a4a", fontSize: "0.62rem",
              marginTop: "0.4rem", wordBreak: "break-all",
            }}>
              order id: {orderId}
              <br />hashlock: {swapHashlock}
            </div>
          </div>
        </div>
      ) : (
        <button
          onClick={handlePost}
          disabled={!isValid || loading}
          style={btnPrimary(!!(isValid && !loading))}
        >
          {loading
            ? <><FaSpinner size={13} style={{ animation: "spin 1s linear infinite" }} /> Generating proof & posting…</>
            : <><RiShieldKeyholeFill size={14} /> Post fBTC Order</>}
        </button>
      )}
    </div>
  );
}

// ── Helpers ───────────────────────────────────────────────────────────────────

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div style={{
      background: "#111118", border: "1px solid #1e1e2e",
      borderRadius: 10, padding: "1.1rem 1.2rem",
      display: "flex", flexDirection: "column", gap: "0.65rem",
    }}>
      <div style={{
        color: "#3a3a4a", fontSize: "0.6rem",
        letterSpacing: "0.15em", textTransform: "uppercase",
      }}>
        {title}
      </div>
      {children}
    </div>
  );
}

function Row({ label, value, highlight }: { label: string; value: string; highlight: boolean }) {
  return (
    <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
      <span style={{ color: "#1e1e2e", fontSize: "0.62rem" }}>{label}</span>
      <span style={{
        color: highlight ? "#ffc800" : "#555",
        fontSize: "0.62rem", fontFamily: "'DM Mono', monospace",
      }}>
        {value}
      </span>
    </div>
  );
}

const chipStyle = (active: boolean): React.CSSProperties => ({
  background: active ? "#ffc800" : "transparent",
  color: active ? "#0a0a0f" : "#555",
  border: `1px solid ${active ? "#ffc800" : "#2a2a3a"}`,
  borderRadius: 6, padding: "0.35rem 0.75rem",
  fontSize: "0.7rem", fontFamily: "'DM Mono', monospace",
  fontWeight: active ? 900 : 400,
  cursor: "pointer", transition: "all 0.15s",
});

const infoBox: React.CSSProperties = {
  display: "flex", alignItems: "flex-start", gap: "0.75rem",
  background: "rgba(255,200,0,0.04)", border: "1px solid rgba(255,200,0,0.1)",
  borderRadius: 10, padding: "1rem",
};
const rateBox: React.CSSProperties = {
  background: "#111118", border: "1px solid #1e1e2e",
  borderRadius: 10, padding: "1rem 1.25rem",
  display: "flex", justifyContent: "space-between", alignItems: "center",
};
const secretBox: React.CSSProperties = {
  background: "#0a0a0f", border: "1px solid #1e1e2e",
  borderRadius: 8, padding: "0.85rem",
  display: "flex", flexDirection: "column", gap: "0.35rem",
};
const labelStyle: React.CSSProperties = {
  color: "#3a3a4a", fontSize: "0.6rem",
  letterSpacing: "0.12em", textTransform: "uppercase", marginBottom: "0.25rem",
};