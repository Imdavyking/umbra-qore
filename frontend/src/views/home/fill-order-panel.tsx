import { useState } from "react";
import { toast } from "react-toastify";
import { FaSpinner, FaSearch, FaSync } from "react-icons/fa";
import { RiTimeLine, RiExchangeLine } from "react-icons/ri";
import { btnPrimary, btnGhost, inputStyle } from "./shared";
import { CONTRACT_ADDRESS } from "../../qore/config";
import {
  erc20Allowance,
  loadTokens,
  publicClient,
  readUmbra,
} from "../../qore/clients";
import { ERC20_ABI } from "../../qore/abi";
import { fetchAllOrders, getFbtcOrder } from "../../qore/chainLogs";
import { explainError } from "../../qore/errors";
import { usePoll } from "../../qore/hooks";
import { sendTx } from "../../qore/tx";
import { useWallet } from "../../qore/wallet";

interface OpenOrder {
  orderId: string;
  fbtcSeller: string;
  alicefethDest: string;
  fbtcAmount: string;
  quotedfethAmount: string;
  hashlock: string;
  expiry: number;
  rateExpiry: number;
}

const EXPIRY_PRESETS = [
  { label: "1h", secs: 3600 },
  { label: "2h", secs: 7200 },
  { label: "4h", secs: 14400 },
  { label: "8h", secs: 28800 },
];

export default function FillOrderPanel() {
  const { address, walletClient } = useWallet();
  const account = walletClient;
  const [manualOrderId, setManualOrderId] = useState("");
  const [selectedOrder, setSelectedOrder] = useState<OpenOrder | null>(null);
  const [bobExpirySeconds, setBobExpirySeconds] = useState(3600);
  const [approveLoading, setApproveLoading] = useState(false);
  const [fillLoading, setFillLoading] = useState(false);
  const [fillStep, setFillStep] = useState<
    "idle" | "approve" | "fill" | "done"
  >("idle");

  const now = Math.floor(Date.now() / 1000);

  // Open orders are read straight from the contract's events — no indexer needed.
  const {
    data,
    loading: loadingOrders,
    refetch,
  } = usePoll(() => fetchAllOrders(), [], 60_000);

  const orders: OpenOrder[] = (data?.fbtc ?? [])
    .filter(
      (o) => !o.isFilled && !o.isRefunded && !o.isWithdrawn && o.expiry > now,
    )
    .map((o) => ({
      orderId: o.orderId,
      fbtcSeller: o.fbtcSeller,
      alicefethDest: o.aliceFETHDestination,
      fbtcAmount: o.fbtcAmount.toString(),
      quotedfethAmount: o.quotedFETHAmount.toString(),
      hashlock: o.hashlock,
      expiry: o.expiry,
      rateExpiry: o.rateExpiry,
    }));

  const toOpen = (o: Awaited<ReturnType<typeof getFbtcOrder>>): OpenOrder => ({
    orderId: o.orderId,
    fbtcSeller: o.fbtcSeller,
    alicefethDest: o.aliceFETHDestination,
    fbtcAmount: o.fbtcAmount.toString(),
    quotedfethAmount: o.quotedFETHAmount.toString(),
    hashlock: o.hashlock,
    expiry: o.expiry,
    rateExpiry: o.rateExpiry,
  });

  // ── Manual order lookup by order id (= the note's nullifier hash) ──────────
  const lookupOrder = async () => {
    const id = manualOrderId.trim();
    if (!/^0x[0-9a-fA-F]{64}$/.test(id))
      return toast.error("Order id must be a 32-byte hex value.");
    try {
      const o = await getFbtcOrder(id as `0x${string}`);
      if (o.fbtcAmount === 0n) return toast.error("Order not found.");
      const block = await publicClient.getBlock();
      if (Number(block.timestamp) >= o.expiry)
        return toast.error("Order has expired.");
      if (o.isFilled) return toast.error("Order already filled.");
      setSelectedOrder(toOpen(o));
      setFillStep("approve");
    } catch (err: any) {
      toast.error("Order not found: " + explainError(err));
    }
  };

  const handleApprove = async () => {
    if (!account || !address || !selectedOrder) return;
    setApproveLoading(true);
    try {
      const t = await loadTokens();
      const quoted = BigInt(selectedOrder.quotedfethAmount);
      // the contract charges the *live* rate at fill time: approve max(quote, live) + 2%
      const live =
        ((await readUmbra<bigint>("getBtcFETHRate")) *
          BigInt(selectedOrder.fbtcAmount)) /
        100_000_000n;
      const base = live > quoted ? live : quoted;
      const required = base + base / 50n; // +2%

      if (
        (await erc20Allowance(t.feth.address, address, CONTRACT_ADDRESS)) >=
        required
      ) {
        toast.info("Allowance already sufficient.");
        setFillStep("fill");
        return;
      }
      await sendTx({
        walletClient: account,
        address: t.feth.address,
        abi: ERC20_ABI as any,
        functionName: "approve",
        args: [CONTRACT_ADDRESS, required],
        skipPreflight: true,
      });
      toast.success("FETH approved!");
      setFillStep("fill");
    } catch (err: any) {
      toast.error(explainError(err));
    } finally {
      setApproveLoading(false);
    }
  };

  const handleFill = async () => {
    if (!account || !selectedOrder) return;
    setFillLoading(true);
    try {
      const block = await publicClient.getBlock();
      const bobExpiry = block.timestamp + BigInt(bobExpirySeconds);
      await sendTx({
        walletClient: account,
        functionName: "fillFbtcOrder",
        args: [selectedOrder.orderId as `0x${string}`, bobExpiry],
      });
      toast.success(
        "Order filled! Alice will reveal the secret — then claim your fBTC.",
      );
      setFillStep("done");
      refetch();
    } catch (err: any) {
      toast.error("Fill failed: " + explainError(err));
    } finally {
      setFillLoading(false);
    }
  };

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
      {/* Info */}
      <div style={infoBox}>
        <RiExchangeLine
          size={14}
          color="#ffc800"
          style={{ flexShrink: 0, marginTop: 2 }}
        />
        <div style={{ fontSize: "0.68rem", color: "#555", lineHeight: 1.8 }}>
          Browse open fBTC orders. Fill one by locking FETH. Once Alice reveals
          her secret, use <b style={{ color: "#aaa" }}>Manage Orders</b> to
          claim your fBTC.
        </div>
      </div>

      {/* Browse open orders */}
      <div style={section}>
        <div
          style={{
            display: "flex",
            justifyContent: "space-between",
            alignItems: "center",
          }}
        >
          <div style={sectionLabel}>Open orders</div>
          <button
            onClick={() => refetch()}
            disabled={loadingOrders}
            style={{
              ...btnGhost,
              width: "auto",
              padding: "0.3rem 0.75rem",
              fontSize: "0.65rem",
            }}
          >
            {loadingOrders ? (
              <FaSpinner
                size={10}
                style={{ animation: "spin 1s linear infinite" }}
              />
            ) : (
              <FaSync size={10} />
            )}
            &nbsp;Refresh
          </button>
        </div>

        {loadingOrders ? (
          <div
            style={{
              textAlign: "center",
              color: "#3a3a4a",
              padding: "1.5rem",
              fontSize: "0.72rem",
            }}
          >
            <FaSpinner
              size={18}
              style={{
                animation: "spin 1s linear infinite",
                marginBottom: "0.5rem",
                display: "block",
                margin: "0 auto 0.5rem",
              }}
            />
            Loading from indexer…
          </div>
        ) : orders.length === 0 ? (
          <div
            style={{
              textAlign: "center",
              color: "#2a2a3a",
              padding: "1.5rem",
              fontSize: "0.72rem",
              letterSpacing: "0.08em",
            }}
          >
            No open orders found
          </div>
        ) : (
          <div
            style={{ display: "flex", flexDirection: "column", gap: "0.6rem" }}
          >
            {orders.map((o) => (
              <OrderCard
                key={o.orderId}
                order={o}
                now={now}
                selected={selectedOrder?.orderId === o.orderId}
                onSelect={() => {
                  setSelectedOrder(o);
                  setFillStep("approve");
                }}
              />
            ))}
          </div>
        )}
      </div>

      {/* Manual lookup */}
      <div style={section}>
        <div style={sectionLabel}>Or enter order ID manually</div>
        <div style={{ display: "flex", gap: "0.5rem" }}>
          <input
            value={manualOrderId}
            onChange={(e) => setManualOrderId(e.target.value)}
            placeholder="0x… order ID"
            style={{ ...inputStyle, flex: 1 }}
          />
          <button
            onClick={lookupOrder}
            style={{
              ...btnGhost,
              width: "auto",
              padding: "0.6rem 1rem",
              flexShrink: 0,
            }}
          >
            <FaSearch size={11} />
          </button>
        </div>
      </div>

      {/* Fill flow */}
      {selectedOrder && fillStep !== "done" && (
        <div
          style={{
            ...section,
            borderColor: "rgba(255,200,0,0.25)",
            background: "rgba(255,200,0,0.03)",
          }}
        >
          <div style={sectionLabel}>Selected order</div>
          <div style={detailGrid}>
            <Detail
              label="Order ID"
              value={selectedOrder.orderId.slice(0, 18) + "…"}
            />
            <Detail
              label="fBTC amount"
              value={Number(selectedOrder.fbtcAmount).toLocaleString() + " sat"}
            />
            <Detail
              label="FETH you lock"
              value={
                (Number(selectedOrder.quotedfethAmount) / 1e18).toLocaleString(
                  undefined,
                  { maximumFractionDigits: 8 },
                ) + " FETH"
              }
              highlight
            />
            <Detail
              label="Expires"
              value={new Date(selectedOrder.expiry * 1000).toLocaleTimeString()}
            />
          </div>

          {/* Bob expiry */}
          <div style={sectionLabel}>Your expiry (must be &lt; Alice's)</div>
          <div style={{ display: "flex", gap: "0.5rem", flexWrap: "wrap" }}>
            {EXPIRY_PRESETS.filter(
              (p) => p.secs < selectedOrder.expiry - now,
            ).map(({ label, secs }) => (
              <button
                key={secs}
                onClick={() => setBobExpirySeconds(secs)}
                style={chipStyle(bobExpirySeconds === secs)}
              >
                {label}
              </button>
            ))}
          </div>
          <p style={{ color: "#3a3a4a", fontSize: "0.62rem", margin: 0 }}>
            <RiTimeLine style={{ verticalAlign: "middle" }} /> Your FETH is
            locked for {bobExpirySeconds / 3600}h. If Alice doesn't reveal in
            time, refund it.
          </p>

          <div
            style={{
              display: "grid",
              gridTemplateColumns: "1fr 1fr",
              gap: "0.6rem",
            }}
          >
            <button
              onClick={handleApprove}
              disabled={approveLoading || fillStep === "fill"}
              style={{
                ...btnPrimary(fillStep === "approve" && !approveLoading),
                opacity: fillStep === "fill" ? 0.4 : 1,
              }}
            >
              {approveLoading ? (
                <FaSpinner
                  size={12}
                  style={{ animation: "spin 1s linear infinite" }}
                />
              ) : null}
              {fillStep === "fill" ? "✓ Approved" : "1. Approve FETH"}
            </button>
            <button
              onClick={handleFill}
              disabled={fillLoading || fillStep !== "fill"}
              style={btnPrimary(fillStep === "fill" && !fillLoading)}
            >
              {fillLoading ? (
                <FaSpinner
                  size={12}
                  style={{ animation: "spin 1s linear infinite" }}
                />
              ) : null}
              2. Fill Order
            </button>
          </div>
        </div>
      )}

      {fillStep === "done" && (
        <div
          style={{
            ...infoBox,
            background: "rgba(255,200,0,0.06)",
            borderColor: "rgba(255,200,0,0.25)",
            padding: "1.5rem",
            flexDirection: "column",
          }}
        >
          <div
            style={{ color: "#ffc800", fontWeight: 900, fontSize: "0.9rem" }}
          >
            🎉 Order filled!
          </div>
          <div
            style={{
              color: "#555",
              fontSize: "0.68rem",
              marginTop: "0.4rem",
              lineHeight: 1.7,
            }}
          >
            Your FETH is locked. Alice will reveal the secret to claim her FETH.
            Once the secret is public, go to{" "}
            <b style={{ color: "#aaa" }}>Manage Orders</b> and paste your FETH
            order ID to claim your fBTC.
          </div>
        </div>
      )}
    </div>
  );
}

// ── Sub-components ────────────────────────────────────────────────────────────

function OrderCard({
  order,
  now,
  selected,
  onSelect,
}: {
  order: OpenOrder;
  now: number;
  selected: boolean;
  onSelect: () => void;
}) {
  const remainMins = Math.floor((order.expiry - now) / 60);
  const rateExpired = now > order.rateExpiry;
  return (
    <button
      onClick={onSelect}
      style={{
        background: selected ? "rgba(255,200,0,0.08)" : "#0a0a0f",
        border: `1px solid ${selected ? "rgba(255,200,0,0.4)" : "#1e1e2e"}`,
        borderRadius: 8,
        padding: "0.9rem 1rem",
        display: "flex",
        justifyContent: "space-between",
        alignItems: "center",
        cursor: "pointer",
        transition: "all 0.15s",
        width: "100%",
        textAlign: "left",
      }}
    >
      <div>
        <div
          style={{ color: "#555", fontSize: "0.62rem", marginBottom: "0.2rem" }}
        >
          Seller: {order.fbtcSeller.slice(0, 8)}…{order.fbtcSeller.slice(-4)}
        </div>
        <div style={{ color: "#fff", fontSize: "0.8rem", fontWeight: 700 }}>
          {Number(order.fbtcAmount).toLocaleString()} sat
        </div>
      </div>
      <div style={{ textAlign: "right" }}>
        <div style={{ color: "#ffc800", fontSize: "0.82rem", fontWeight: 700 }}>
          {(Number(order.quotedfethAmount) / 1e18).toLocaleString(undefined, {
            maximumFractionDigits: 8,
          })}
          FETH
        </div>
        <div
          style={{
            color: rateExpired ? "#f87171" : "#3a3a4a",
            fontSize: "0.6rem",
            marginTop: "0.2rem",
          }}
        >
          {rateExpired ? "⚠ rate expired" : `${remainMins}m remaining`}
        </div>
      </div>
    </button>
  );
}

function Detail({
  label,
  value,
  highlight,
}: {
  label: string;
  value: string;
  highlight?: boolean;
}) {
  return (
    <div style={{ display: "flex", justifyContent: "space-between" }}>
      <span style={{ color: "#3a3a4a", fontSize: "0.62rem" }}>{label}</span>
      <span
        style={{
          color: highlight ? "#ffc800" : "#aaa",
          fontSize: "0.62rem",
          fontFamily: "'DM Mono', monospace",
        }}
      >
        {value}
      </span>
    </div>
  );
}

// ── Styles ────────────────────────────────────────────────────────────────────

const section: React.CSSProperties = {
  background: "#111118",
  border: "1px solid #1e1e2e",
  borderRadius: 10,
  padding: "1.1rem 1.2rem",
  display: "flex",
  flexDirection: "column",
  gap: "0.65rem",
};
const sectionLabel: React.CSSProperties = {
  color: "#3a3a4a",
  fontSize: "0.6rem",
  letterSpacing: "0.15em",
  textTransform: "uppercase",
};
const detailGrid: React.CSSProperties = {
  display: "flex",
  flexDirection: "column",
  gap: "0.45rem",
  background: "#0a0a0f",
  borderRadius: 8,
  padding: "0.8rem",
};
const infoBox: React.CSSProperties = {
  display: "flex",
  alignItems: "flex-start",
  gap: "0.75rem",
  background: "rgba(255,200,0,0.04)",
  border: "1px solid rgba(255,200,0,0.1)",
  borderRadius: 10,
  padding: "1rem",
};
const chipStyle = (active: boolean): React.CSSProperties => ({
  background: active ? "#ffc800" : "transparent",
  color: active ? "#0a0a0f" : "#555",
  border: `1px solid ${active ? "#ffc800" : "#2a2a3a"}`,
  borderRadius: 6,
  padding: "0.35rem 0.75rem",
  fontSize: "0.7rem",
  fontFamily: "'DM Mono', monospace",
  fontWeight: active ? 900 : 400,
  cursor: "pointer",
  transition: "all 0.15s",
});
