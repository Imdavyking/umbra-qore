import { useEffect, useState } from "react";
import { formatUnits } from "viem";
import { RiShieldKeyholeFill } from "react-icons/ri";
import { StatCard, shortenAddress } from "./shared";
import DepositTab from "./deposit-tab";
import WithdrawTab from "./withdraw-tab";
import SwapTab from "./swap-tab";
import YieldTab from "./yield-tab";
import SetupTab from "./setup-tab";
import { useWallet } from "../../qore/wallet";
import { usePqc } from "../../qore/pqc";
import { usePoll } from "../../qore/hooks";
import { erc20Balance, loadTokens, readUmbra } from "../../qore/clients";
import { NETWORK, NETWORK_NAME } from "../../qore/config";
import { getWindow } from "../../qore/native";

type AppTab = "deposit" | "withdraw" | "swap" | "yield" | "setup";

const TABS: { key: AppTab; label: string; icon: string; desc: string }[] = [
  { key: "deposit", label: "Deposit", icon: "↓", desc: "Private pool" },
  { key: "swap", label: "Swap", icon: "⇄", desc: "fBTC ↔ FETH" },
  { key: "withdraw", label: "Withdraw", icon: "↑", desc: "ZK exit" },
  { key: "yield", label: "Yield", icon: "🌱", desc: "Earn on fBTC" },
  { key: "setup", label: "Setup", icon: "🛡", desc: "PQC · window" },
];

export default function UmbraHome() {
  const { address } = useWallet();
  const { keyMatchesChain, onChain } = usePqc();
  const [tab, setTab] = useState<AppTab>("deposit");
  const [mounted, setMounted] = useState(false);
  useEffect(() => setMounted(true), []);

  const { data: leafCount } = usePoll(() => readUmbra<number>("nextLeafIndex"), [], 8000);
  const { data: btcRate } = usePoll(() => readUmbra<bigint>("getBtcFETHRate"), [], 30000);
  const { data: btcPrice } = usePoll(() => readUmbra<readonly [bigint, number]>("getBtcUsdPrice"), [], 30000);
  const { data: quotedFeth } = usePoll(() => readUmbra<bigint>("getQuotedFETHAmount"), [], 30000);
  const { data: balances } = usePoll(
    async () => {
      if (!address) return undefined;
      const t = await loadTokens();
      const [b, e] = await Promise.all([erc20Balance(t.fbtc.address, address), erc20Balance(t.feth.address, address)]);
      return { fbtc: b, feth: e, fbtcDec: t.fbtc.decimals, fethDec: t.feth.decimals };
    },
    [address], 8000, !!address,
  );
  const { data: win } = usePoll(
    async () => (address ? getWindow(address).catch(() => undefined) : undefined),
    [address], 15000, !!address,
  );

  const poolDepositCount = leafCount ? Number(leafCount) : 0;
  const btcPriceDisplay = btcPrice
    ? `$${(Number(btcPrice[0]) / 10 ** Number(btcPrice[1])).toLocaleString(undefined, { maximumFractionDigits: 0 })}`
    : "—";
  const payoutDisplay = quotedFeth != null
    ? `${Number(formatUnits(quotedFeth, 18)).toLocaleString(undefined, { maximumFractionDigits: 4 })} FETH`
    : "—";
  const fBTCDisplay = balances ? Number(formatUnits(balances.fbtc, balances.fbtcDec)).toFixed(8) : "—";
  const fethDisplay = balances ? Number(formatUnits(balances.feth, balances.fethDec)).toFixed(4) : "—";
  const pqcOk = keyMatchesChain;
  const pqcRegistered = address ? onChain[address.toLowerCase()]?.registered : undefined;
  const windowLive = !!win?.live;

  return (
    <div
      style={{
        minHeight: "100vh",
        background: "#080810",
        color: "#fff",
        fontFamily: "'DM Mono', 'Courier New', monospace",
        overflowX: "hidden",
      }}
    >
      {/* Animated grid */}
      <div
        style={{
          position: "fixed",
          inset: 0,
          zIndex: 0,
          backgroundImage: `
          linear-gradient(rgba(255,200,0,0.03) 1px, transparent 1px),
          linear-gradient(90deg, rgba(255,200,0,0.03) 1px, transparent 1px)
        `,
          backgroundSize: "48px 48px",
          pointerEvents: "none",
        }}
      />

      {/* Top glow */}
      <div
        style={{
          position: "fixed",
          top: "-20%",
          left: "50%",
          transform: "translateX(-50%)",
          width: "60vw",
          height: "60vw",
          borderRadius: "50%",
          background:
            "radial-gradient(circle, rgba(255,200,0,0.06) 0%, transparent 60%)",
          pointerEvents: "none",
          zIndex: 0,
        }}
      />

      {/* BTC corner accent — top right */}
      <div
        style={{
          position: "fixed",
          top: 24,
          right: 24,
          zIndex: 0,
          opacity: 0.04,
          fontSize: "12rem",
          lineHeight: 1,
          color: "#f7931a",
          pointerEvents: "none",
          fontWeight: 900,
          letterSpacing: "-0.05em",
        }}
      >
        ₿
      </div>

      <div
        style={{
          position: "relative",
          zIndex: 1,
          maxWidth: 620,
          margin: "0 auto",
          padding: "3rem 1.5rem 6rem",
          opacity: mounted ? 1 : 0,
          transition: "opacity 0.4s ease",
        }}
      >
        {/* ── Header ───────────────────────────────────────────── */}
        <header style={{ textAlign: "center", marginBottom: "2.5rem" }}>
          {/* Badge */}
          <div
            style={{
              display: "inline-flex",
              alignItems: "center",
              gap: "0.5rem",
              fontSize: "0.6rem",
              letterSpacing: "0.25em",
              textTransform: "uppercase",
              color: "#ffc800",
              border: "1px solid rgba(255,200,0,0.2)",
              borderRadius: 2,
              padding: "0.25rem 0.9rem",
              marginBottom: "1.5rem",
              background: "rgba(255,200,0,0.04)",
            }}
          >
            <RiShieldKeyholeFill size={10} />
            Umbra · Private Bitcoin DeFi · QoreChain
          </div>

          {/* Hero headline */}
          <h1
            style={{
              fontSize: "clamp(2.6rem, 9vw, 4.4rem)",
              fontWeight: 900,
              letterSpacing: "-0.05em",
              margin: 0,
              lineHeight: 1.0,
            }}
          >
            fBTC.
            <br />
            <span style={{ color: "#ffc800" }}>Your Wallet.</span>
          </h1>

          {/* Subheadline */}
          <p
            style={{
              color: "#444460",
              fontSize: "0.75rem",
              marginTop: "1rem",
              letterSpacing: "0.04em",
              lineHeight: 1.9,
            }}
          >
            ZK privacy
            <br />
            <span style={{ color: "#2a2a3e" }}>
              · ML-DSA-87 post-quantum authorisation ·
            </span>
          </p>

          {/* Feature pills */}
          <div
            style={{
              display: "flex",
              justifyContent: "center",
              flexWrap: "wrap",
              gap: "0.5rem",
              marginTop: "1.2rem",
            }}
          >
            {[
              { label: "ZK anonymous", color: "#a78bfa" },
              { label: "Non-custodial", color: "#22c55e" },
              { label: "PQC-authorised", color: "#3b82f6" },
            ].map(({ label, color }) => (
              <span
                key={label}
                style={{
                  fontSize: "0.58rem",
                  letterSpacing: "0.1em",
                  color,
                  background: `${color}12`,
                  border: `1px solid ${color}30`,
                  borderRadius: 3,
                  padding: "0.15rem 0.6rem",
                  textTransform: "uppercase",
                }}
              >
                {label}
              </span>
            ))}
          </div>

          {/* Connected address */}
          {address && (
            <div
              style={{
                display: "inline-block",
                marginTop: "1rem",
                fontSize: "0.6rem",
                color: "#22c55e",
                border: "1px solid rgba(34,197,94,0.2)",
                borderRadius: 4,
                padding: "0.2rem 0.75rem",
                letterSpacing: "0.1em",
                background: "rgba(34,197,94,0.04)",
              }}
            >
              ● {shortenAddress(address)}
            </div>
          )}
          {address && (
            <div style={{ display: "flex", justifyContent: "center", gap: "0.4rem", marginTop: "0.6rem", flexWrap: "wrap" }}>
              {[
                { ok: pqcRegistered, label: pqcRegistered ? "PQC key registered" : "PQC key: not registered" },
                { ok: pqcOk, label: pqcOk ? "key loaded" : "key not loaded" },
                { ok: windowLive, label: windowLive ? "EVM window live" : "no EVM window" },
              ].map(({ ok, label }) => (
                <button
                  key={label}
                  onClick={() => setTab("setup")}
                  style={{
                    cursor: "pointer", fontSize: "0.55rem", letterSpacing: "0.08em", textTransform: "uppercase",
                    borderRadius: 3, padding: "0.15rem 0.55rem", background: "transparent",
                    color: ok ? "#22c55e" : "#f59e0b",
                    border: `1px solid ${ok ? "rgba(34,197,94,0.3)" : "rgba(245,158,11,0.35)"}`,
                  }}
                >
                  {ok ? "✓" : "!"} {label}
                </button>
              ))}
            </div>
          )}
        </header>

        {/* ── Stats row ────────────────────────────────────────── */}
        <div
          style={{
            display: "grid",
            gridTemplateColumns: "1fr 1fr 1fr 1fr",
            gap: "0.5rem",
            marginBottom: "0.5rem",
          }}
        >
          <StatCard label="BTC/USD" value={btcPriceDisplay} highlight />
          <StatCard
            label="1 fBTC →"
            value={
              btcRate
                ? `${Number(formatUnits(btcRate, 18)).toLocaleString(undefined, { maximumFractionDigits: 2 })} FETH`
                : "—"
            }
            highlight
          />
          <StatCard label="Pool depth" value={poolDepositCount} />
          <StatCard
            label="Tree capacity"
            value={leafCount != null ? `${poolDepositCount} / 1024` : "—"}
          />
        </div>

        {/* Wallet balances */}
        {address && (
          <div
            style={{
              display: "grid",
              gridTemplateColumns: "1fr 1fr",
              gap: "0.5rem",
              marginBottom: "1.75rem",
            }}
          >
            <StatCard label="Your fBTC" value={fBTCDisplay} />
            <StatCard label="Your FETH" value={fethDisplay} />
          </div>
        )}
        {!address && <div style={{ marginBottom: "1.75rem" }} />}

        {/* ── Tab nav ──────────────────────────────────────────── */}
        <div
          style={{
            display: "grid",
            gridTemplateColumns: "repeat(5, 1fr)",
            background: "#0e0e18",
            border: "1px solid #1a1a28",
            borderRadius: 12,
            padding: 4,
            marginBottom: "1.5rem",
            gap: 4,
          }}
        >
          {TABS.map(({ key, label, icon, desc }) => {
            const isActive = tab === key;
            const accentColor = key === "yield" ? "#22c55e" : "#ffc800";
            return (
              <button
                key={key}
                onClick={() => setTab(key)}
                style={{
                  background: isActive ? "#16162a" : "transparent",
                  color: isActive ? accentColor : "#333348",
                  border: isActive
                    ? `1px solid ${accentColor}30`
                    : "1px solid transparent",
                  borderRadius: 8,
                  padding: "0.65rem 0.3rem 0.5rem",
                  fontSize: "0.62rem",
                  fontFamily: "'DM Mono', monospace",
                  fontWeight: 700,
                  letterSpacing: "0.06em",
                  textTransform: "uppercase",
                  cursor: "pointer",
                  transition: "all 0.15s",
                  display: "flex",
                  flexDirection: "column",
                  alignItems: "center",
                  gap: "0.15rem",
                  lineHeight: 1.3,
                }}
              >
                <span style={{ fontSize: "1rem", lineHeight: 1 }}>{icon}</span>
                <span>{label}</span>
                <span
                  style={{
                    fontSize: "0.48rem",
                    color: isActive ? `${accentColor}99` : "#222234",
                    letterSpacing: "0.04em",
                    fontWeight: 400,
                    textTransform: "none",
                  }}
                >
                  {desc}
                </span>
              </button>
            );
          })}
        </div>

        {/* ── Active tab indicator bar ─────────────────────────── */}
        <div
          style={{
            height: 2,
            background: "#0e0e18",
            borderRadius: 1,
            marginBottom: "1.5rem",
            overflow: "hidden",
            position: "relative",
          }}
        >
          <div
            style={{
              position: "absolute",
              height: "100%",
              width: `${100 / TABS.length}%`,
              left: `${(TABS.findIndex((t) => t.key === tab) / TABS.length) * 100}%`,
              background: tab === "yield" ? "#22c55e" : "#ffc800",
              borderRadius: 1,
              transition: "left 0.25s cubic-bezier(0.4,0,0.2,1)",
            }}
          />
        </div>

        {/* ── Tab content ──────────────────────────────────────── */}
        <div style={{ animation: "fadeIn 0.2s ease" }}>
          {tab === "swap" && <SwapTab />}
          {tab === "deposit" && <DepositTab payoutDisplay={payoutDisplay} />}
          {tab === "withdraw" && <WithdrawTab />}
          {tab === "yield" && <YieldTab />}
          {tab === "setup" && <SetupTab />}
        </div>

        {/* ── Footer ───────────────────────────────────────────── */}
        <footer
          style={{
            marginTop: "3.5rem",
            textAlign: "center",
            color: "#1a1a28",
            fontSize: "0.55rem",
            letterSpacing: "0.18em",
            textTransform: "uppercase",
            lineHeight: 2,
          }}
        >
          <div>Umbra · QoreChain {NETWORK_NAME} · EVM {NETWORK.evmChainId}</div>
          <div style={{ color: "#141420" }}>
            Noir · UltraHonk · ML-DSA-87 · QoreSeal · ERC-4626
          </div>
        </footer>
      </div>

      <style>{`
        @import url('https://fonts.googleapis.com/css2?family=DM+Mono:ital,wght@0,300;0,400;0,500;1,300;1,400;1,500&display=swap');

        @keyframes spin    { to { transform: rotate(360deg); } }
        @keyframes fadeIn  { from { opacity: 0; transform: translateY(4px); } to { opacity: 1; transform: none; } }
        @keyframes pulse   { 0%,100% { opacity:1; } 50% { opacity:0.4; } }

        * { box-sizing: border-box; }
        textarea, input { caret-color: #ffc800; }
        ::selection { background: rgba(255,200,0,0.15); }
        ::-webkit-scrollbar { width: 4px; }
        ::-webkit-scrollbar-track { background: #080810; }
        ::-webkit-scrollbar-thumb { background: #1a1a28; border-radius: 2px; }
        button { font-family: 'DM Mono', monospace; }
      `}</style>
    </div>
  );
}
