import React, { useState } from "react";
import { toast } from "react-toastify";
import { FaSpinner, FaUpload, FaSync } from "react-icons/fa";
import {
  RiArrowRightLine,
  RiRefund2Line,
  RiMoneyDollarCircleLine,
} from "react-icons/ri";
import { btnPrimary, inputStyle, btnGhost } from "./shared";
import { fetchAllOrders, getFETHOrder, getFbtcOrder } from "../../qore/chainLogs";
import { publicClient, readUmbra } from "../../qore/clients";
import { explainError } from "../../qore/errors";
import { usePoll } from "../../qore/hooks";
import { sendTx } from "../../qore/tx";
import { useWallet } from "../../qore/wallet";

// ── Types ─────────────────────────────────────────────────────────────────────

type ActionMode =
  | "withdraw_feth"
  | "withdraw_fbtc"
  | "refund_fbtc"
  | "refund_feth";

interface OrderStatus {
  isWithdrawn: boolean;
  isRefunded: boolean;
  isFilled: boolean;
  isExpired: boolean;
  swapInitiated: boolean;
  secretRevealed: boolean;
  fethAmount?: string;
  fbtcAmount?: string;
  hashlock?: string;
  expiry?: number;
}

interface ClaimableFethOrder {
  fethOrderId: string;
  fbtcOrderId: string;
  fethAmount: string;
  expiry: number;
  hashlock: string;
}

interface ClaimableFbtcOrder {
  fbtcOrderId: string;
  fbtcAmount: string;
  expiry: number;
}

interface RefundableFbtcOrder {
  fbtcOrderId: string;
  fbtcAmount: string;
  expiry: number;
}

interface RefundableFethOrder {
  fethOrderId: string;
  fethAmount: string;
  expiry: number;
}

const same = (a?: string, b?: string) => !!a && !!b && a.toLowerCase() === b.toLowerCase();

// ── Data hooks: orders come straight from the contract's events + views ───────

function useOrders(active: boolean) {
  const { data, loading, refetch } = usePoll(() => fetchAllOrders(), [], 45_000, active);
  const [hidden, setHidden] = useState<Set<string>>(new Set());
  const remove = (id: string) => setHidden((prev) => new Set([...prev, id]));
  return { data, scanning: loading, scan: async () => { refetch(); }, hidden, remove };
}

function useClaimableFethOrders(active: boolean) {
  const { address } = useWallet();
  const now = Math.floor(Date.now() / 1000);
  const { data, scanning, scan, hidden, remove } = useOrders(active);
  const orders: ClaimableFethOrder[] = (data?.feth ?? [])
    .filter((o) => same(o.FETHBuyer, address) && !o.isWithdrawn && !o.isRefunded && o.expiry > now)
    .map((o) => ({
      fethOrderId: o.orderId,
      fbtcOrderId: o.fbtcOrderId,
      fethAmount: o.FETHAmount.toString(),
      expiry: o.expiry,
      hashlock: o.hashlock,
    }))
    .filter((o) => !hidden.has(o.fethOrderId));
  return { orders, scanning, scan, remove };
}

function useClaimableFbtcOrders(active: boolean) {
  const { address } = useWallet();
  const { data, scanning, scan, hidden, remove } = useOrders(active);
  // `secret` is public state on the fBTC order, so "revealed" is a plain field check.
  const orders: ClaimableFbtcOrder[] = (data?.fbtc ?? [])
    .filter(
      (o) =>
        same(o.fbtcBuyer, address) && o.isFilled && !o.isWithdrawn && !o.isRefunded &&
        BigInt(o.secret) !== 0n,
    )
    .map((o) => ({ fbtcOrderId: o.orderId, fbtcAmount: o.fbtcAmount.toString(), expiry: o.expiry }))
    .filter((o) => !hidden.has(o.fbtcOrderId));
  return { orders, scanning, scan, remove };
}

function useRefundableFbtcOrders(active: boolean) {
  const { address } = useWallet();
  const now = Math.floor(Date.now() / 1000);
  const { data, scanning, scan, hidden, remove } = useOrders(active);
  // refundFbtc: expired, not withdrawn/refunded, and the secret was never revealed
  const orders: RefundableFbtcOrder[] = (data?.fbtc ?? [])
    .filter(
      (o) =>
        same(o.fbtcSeller, address) && !o.isWithdrawn && !o.isRefunded && !o.swapInitiated &&
        o.expiry <= now,
    )
    .map((o) => ({ fbtcOrderId: o.orderId, fbtcAmount: o.fbtcAmount.toString(), expiry: o.expiry }))
    .filter((o) => !hidden.has(o.fbtcOrderId));
  return { orders, scanning, scan, remove };
}

function useRefundableFethOrders(active: boolean) {
  const { address } = useWallet();
  const now = Math.floor(Date.now() / 1000);
  const { data, scanning, scan, hidden, remove } = useOrders(active);
  const orders: RefundableFethOrder[] = (data?.feth ?? [])
    .filter((o) => same(o.FETHSeller, address) && !o.isWithdrawn && !o.isRefunded && o.expiry <= now)
    .map((o) => ({ fethOrderId: o.orderId, fethAmount: o.FETHAmount.toString(), expiry: o.expiry }))
    .filter((o) => !hidden.has(o.fethOrderId));
  return { orders, scanning, scan, remove };
}

// ── Presentational components ─────────────────────────────────────────────────

function OrderListSection({
  title,
  scanning,
  onRefresh,
  connected,
  emptyText,
  children,
}: {
  title: string;
  scanning: boolean;
  onRefresh: () => void;
  connected: boolean;
  emptyText: string;
  children: React.ReactNode;
}) {
  const count = React.Children.count(children);
  return (
    <div style={styles.section}>
      <div
        style={{
          display: "flex",
          justifyContent: "space-between",
          alignItems: "center",
        }}
      >
        <div style={styles.sectionLabel}>{title}</div>
        <button
          onClick={onRefresh}
          disabled={scanning}
          style={{
            ...btnGhost,
            width: "auto",
            padding: "0.3rem 0.65rem",
            fontSize: "0.62rem",
          }}
        >
          {scanning ? (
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

      {!connected && (
        <div style={styles.emptyState}>Connect wallet to see your orders</div>
      )}

      {connected && scanning && (
        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: "0.5rem",
            color: "#3a3a4a",
            fontSize: "0.68rem",
            padding: "0.25rem 0",
          }}
        >
          <FaSpinner
            size={11}
            style={{ animation: "spin 1s linear infinite" }}
          />{" "}
          Loading from indexer…
        </div>
      )}

      {connected && !scanning && count === 0 && (
        <div style={styles.emptyState}>{emptyText}</div>
      )}

      {children}
    </div>
  );
}

function OrderCard({
  id,
  primaryValue,
  badgeLabel,
  badgeColor,
  subLabel,
  selected,
  onClick,
}: {
  id: string;
  primaryValue: string;
  badgeLabel: string;
  badgeColor: string;
  subLabel: string;
  selected: boolean;
  onClick: () => void;
}) {
  return (
    <button
      onClick={onClick}
      style={{
        background: selected ? "rgba(255,200,0,0.08)" : "#0a0a0f",
        border: `1px solid ${selected ? "rgba(255,200,0,0.4)" : "#1e1e2e"}`,
        borderRadius: 8,
        padding: "0.85rem 1rem",
        cursor: "pointer",
        textAlign: "left",
        width: "100%",
        transition: "all 0.15s",
      }}
    >
      <div
        style={{
          display: "flex",
          justifyContent: "space-between",
          alignItems: "center",
        }}
      >
        <div>
          <div
            style={{ color: "#ffc800", fontSize: "0.82rem", fontWeight: 700 }}
          >
            {primaryValue}
          </div>
          <div
            style={{
              color: "#3a3a4a",
              fontSize: "0.6rem",
              marginTop: "0.2rem",
              fontFamily: "'DM Mono', monospace",
            }}
          >
            {id.slice(0, 10)}…{id.slice(-6)}
          </div>
        </div>
        <div style={{ textAlign: "right" }}>
          <div
            style={{ color: badgeColor, fontSize: "0.62rem", fontWeight: 700 }}
          >
            {badgeLabel}
          </div>
          <div
            style={{
              color: selected ? "#ffc800" : "#2a2a3a",
              fontSize: "0.58rem",
              marginTop: "0.15rem",
            }}
          >
            {subLabel}
          </div>
        </div>
      </div>
    </button>
  );
}

function OrderLookup({
  mode,
  orderId,
  onOrderIdChange,
  onLookup,
  loading,
  orderStatus,
  statusMsg,
}: {
  mode: ActionMode;
  orderId: string;
  onOrderIdChange: (v: string) => void;
  onLookup: () => void;
  loading: boolean;
  orderStatus: OrderStatus | null;
  statusMsg: { text: string; color: string } | null;
}) {
  return (
    <div style={styles.section}>
      <div style={styles.sectionLabel}>
        {mode.includes("feth") ? "FETH order ID" : "fBTC order ID"}
      </div>
      <div style={{ display: "flex", gap: "0.5rem" }}>
        <input
          value={orderId}
          onChange={(e) => onOrderIdChange(e.target.value)}
          placeholder="0x…"
          style={{ ...inputStyle, flex: 1 }}
        />
        <button
          onClick={onLookup}
          disabled={loading || !orderId.trim()}
          style={{
            ...btnPrimary(!!(orderId.trim() && !loading)),
            width: "auto",
            padding: "0.6rem 1rem",
            flexShrink: 0,
          }}
        >
          {loading ? (
            <FaSpinner
              size={11}
              style={{ animation: "spin 1s linear infinite" }}
            />
          ) : (
            "Check"
          )}
        </button>
      </div>

      {orderStatus && (
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            gap: "0.4rem",
            background: "#0a0a0f",
            borderRadius: 8,
            padding: "0.85rem",
          }}
        >
          <StatusRow
            label="Withdrawn"
            value={orderStatus.isWithdrawn ? "Yes" : "No"}
            bad={orderStatus.isWithdrawn}
          />
          <StatusRow
            label="Refunded"
            value={orderStatus.isRefunded ? "Yes" : "No"}
            bad={orderStatus.isRefunded}
          />
          {orderStatus.expiry && (
            <StatusRow
              label="Expiry"
              value={new Date(orderStatus.expiry * 1000).toLocaleString()}
              bad={orderStatus.isExpired}
            />
          )}
          {mode === "withdraw_fbtc" && (
            <StatusRow
              label="Secret revealed"
              value={orderStatus.secretRevealed ? "Yes ✓" : "Not yet"}
              good={orderStatus.secretRevealed}
            />
          )}
          {orderStatus.fethAmount && (
            <StatusRow
              label="FETH amount"
              value={
                (Number(orderStatus.fethAmount) / 1e18).toLocaleString(
                  undefined,
                  { maximumFractionDigits: 8 },
                ) + " FETH"
              }
            />
          )}
          {orderStatus.fbtcAmount && (
            <StatusRow
              label="fBTC amount"
              value={orderStatus.fbtcAmount + " sat"}
            />
          )}
        </div>
      )}

      {statusMsg && (
        <div
          style={{
            color: statusMsg.color,
            fontSize: "0.68rem",
            padding: "0.6rem",
            background: statusMsg.color + "10",
            borderRadius: 6,
            lineHeight: 1.6,
          }}
        >
          {statusMsg.text}
        </div>
      )}
    </div>
  );
}

function SecretInput({
  secret,
  onSecretChange,
  onFileLoad,
}: {
  secret: string;
  onSecretChange: (v: string) => void;
  onFileLoad: (f: File) => void;
}) {
  return (
    <div style={styles.section}>
      <div style={styles.sectionLabel}>Your swap secret</div>
      <input
        value={secret}
        onChange={(e) => onSecretChange(e.target.value)}
        placeholder="0x… (your secret from umbra-swap-secret.json)"
        style={inputStyle}
      />
      <label
        htmlFor="secret-file"
        style={styles.uploadLabel}
        onMouseEnter={(e) => (e.currentTarget.style.borderColor = "#555")}
        onMouseLeave={(e) => (e.currentTarget.style.borderColor = "#1e1e2e")}
      >
        <FaUpload size={10} /> Upload umbra-swap-secret.json
        <input
          id="secret-file"
          type="file"
          accept=".json"
          style={{ display: "none" }}
          onChange={(e) => {
            const f = e.target.files?.[0];
            if (f) onFileLoad(f);
          }}
        />
      </label>
      {secret && (
        <p
          style={{
            color: "#3a3a4a",
            fontSize: "0.62rem",
            margin: 0,
            wordBreak: "break-all",
          }}
        >
          Secret: {secret.slice(0, 22)}…
        </p>
      )}
    </div>
  );
}

function HintBox({ mode }: { mode: ActionMode }) {
  const hints: Record<ActionMode, { title: string; body: string }> = {
    withdraw_feth: {
      title: "Alice claims FETH",
      body: "Your filled orders appear above. Select one, paste your secret, and claim. This publishes the secret on-chain so Bob can then claim his fBTC.",
    },
    withdraw_fbtc: {
      title: "Bob claims fBTC",
      body: "Your ready-to-claim orders appear above — these are orders where Alice has already revealed her secret. Select one and claim. No secret input needed.",
    },
    refund_fbtc: {
      title: "Alice refunds fBTC",
      body: "Your expired unfilled orders appear above. Select one and refund. Only works if the order was never filled — if Bob locked FETH, he must refund his side first.",
    },
    refund_feth: {
      title: "Bob refunds FETH",
      body: "Your expired FETH orders appear above — these are orders where Alice never revealed the secret. Select one and reclaim your FETH.",
    },
  };
  const h = hints[mode];
  return (
    <div
      style={{
        background: "rgba(255,200,0,0.02)",
        border: "1px solid #1e1e2e",
        borderRadius: 8,
        padding: "0.85rem 1rem",
      }}
    >
      <div
        style={{
          color: "#555",
          fontSize: "0.65rem",
          fontWeight: 700,
          marginBottom: "0.25rem",
        }}
      >
        {h.title}
      </div>
      <div style={{ color: "#3a3a4a", fontSize: "0.62rem", lineHeight: 1.8 }}>
        {h.body}
      </div>
    </div>
  );
}

function StatusRow({
  label,
  value,
  good,
  bad,
}: {
  label: string;
  value: string;
  good?: boolean;
  bad?: boolean;
}) {
  return (
    <div style={{ display: "flex", justifyContent: "space-between" }}>
      <span style={{ color: "#3a3a4a", fontSize: "0.62rem" }}>{label}</span>
      <span
        style={{
          color: good ? "#22c55e" : bad ? "#f87171" : "#aaa",
          fontSize: "0.62rem",
        }}
      >
        {value}
      </span>
    </div>
  );
}

// ── Main panel ────────────────────────────────────────────────────────────────

const isBytes32 = (v: string) => /^0x[0-9a-fA-F]{64}$/.test(v.trim());

export default function ManageOrdersPanel() {
  const { walletClient } = useWallet();
  const account = walletClient;

  const [mode, setMode] = useState<ActionMode>("withdraw_feth");
  const [orderId, setOrderId] = useState("");
  const [secret, setSecret] = useState("");
  const [orderStatus, setOrderStatus] = useState<OrderStatus | null>(null);
  const [lookupLoading, setLookupLoading] = useState(false);
  const [actionLoading, setActionLoading] = useState(false);

  const claimFeth = useClaimableFethOrders(mode === "withdraw_feth");
  const claimFbtc = useClaimableFbtcOrders(mode === "withdraw_fbtc");
  const refundFbtc = useRefundableFbtcOrders(mode === "refund_fbtc");
  const refundFeth = useRefundableFethOrders(mode === "refund_feth");

  /** FETH modes accept either the FETH order id or the fBTC order id it was derived from. */
  const resolveFethId = async (id: `0x${string}`) => {
    const direct = await getFETHOrder(id);
    if (direct.FETHAmount !== 0n) return direct;
    const derived = await readUmbra<`0x${string}`>("FETHOrderIdFor", [id]);
    return getFETHOrder(derived);
  };

  const lookupOrder = async (overrideId?: string) => {
    const id = (overrideId ?? orderId).trim();
    if (!id) return;
    if (!isBytes32(id)) return toast.error("Order id must be a 32-byte hex value.");
    setLookupLoading(true);
    setOrderStatus(null);
    try {
      const now = Number((await publicClient.getBlock()).timestamp);
      if (mode === "withdraw_feth" || mode === "refund_feth") {
        const o = await resolveFethId(id as `0x${string}`);
        if (o.FETHAmount === 0n) throw new Error("No FETH order with that id.");
        setOrderStatus({
          isWithdrawn: o.isWithdrawn,
          isRefunded: o.isRefunded,
          isFilled: false,
          isExpired: now >= o.expiry,
          swapInitiated: false,
          secretRevealed: false,
          fethAmount: o.FETHAmount.toString(),
          expiry: o.expiry,
          hashlock: o.hashlock,
        });
      } else {
        const o = await getFbtcOrder(id as `0x${string}`);
        if (o.fbtcAmount === 0n) throw new Error("No fBTC order with that id.");
        setOrderStatus({
          isWithdrawn: o.isWithdrawn,
          isRefunded: o.isRefunded,
          isFilled: o.isFilled,
          isExpired: now >= o.expiry,
          swapInitiated: o.swapInitiated,
          secretRevealed: BigInt(o.secret) !== 0n,
          fbtcAmount: o.fbtcAmount.toString(),
          expiry: o.expiry,
          hashlock: o.hashlock,
        });
      }
    } catch (err: any) {
      toast.error("Lookup failed: " + explainError(err));
    } finally {
      setLookupLoading(false);
    }
  };

  const selectOrder = (id: string) => {
    setOrderId(id);
    lookupOrder(id);
  };

  const loadSecretFromFile = (file: File) => {
    const r = new FileReader();
    r.onload = (ev) => {
      try {
        const d = JSON.parse(ev.target?.result as string);
        if (d.swapSecret) setSecret(d.swapSecret);
      } catch {
        toast.error("Invalid secret file.");
      }
    };
    r.readAsText(file);
  };

  // ── Tx helper ────────────────────────────────────────────────────────────────
  const exec = async (
    call: () => Promise<{ functionName: string; args: readonly unknown[] }>,
    onSuccess: () => void,
    successMsg: string,
  ) => {
    if (!account) return toast.error("Connect your wallet.");
    setActionLoading(true);
    try {
      const { functionName, args } = await call();
      await sendTx({ walletClient: account, functionName, args });
      toast.success(successMsg);
      setOrderStatus((p) =>
        p
          ? {
              ...p,
              isWithdrawn: mode.startsWith("withdraw"),
              isRefunded: mode.startsWith("refund"),
            }
          : null,
      );
      onSuccess();
    } catch (err: any) {
      toast.error(explainError(err));
    } finally {
      setActionLoading(false);
    }
  };

  const fethIdFor = async () => (await resolveFethId(orderId.trim() as `0x${string}`)).orderId;

  const handleWithdrawFeth = () =>
    exec(
      async () => {
        if (!isBytes32(secret)) throw new Error("Secret must be a 32-byte hex value (0x…).");
        return { functionName: "withdrawFETH", args: [await fethIdFor(), secret.trim()] };
      },
      () => claimFeth.remove(orderId),
      "FETH claimed! Your secret is now public — Bob can claim fBTC.",
    );

  const handleWithdrawFbtc = () =>
    exec(
      async () => ({ functionName: "withdrawFbtc", args: [orderId.trim()] }),
      () => claimFbtc.remove(orderId),
      "fBTC claimed! Swap complete.",
    );

  const handleRefundFbtc = () =>
    exec(
      async () => ({ functionName: "refundFbtc", args: [orderId.trim()] }),
      () => refundFbtc.remove(orderId),
      "fBTC refunded back to the seller.",
    );

  const handleRefundFeth = () =>
    exec(
      async () => ({ functionName: "refundFETH", args: [await fethIdFor()] }),
      () => refundFeth.remove(orderId),
      "FETH refunded back to you.",
    );

  // ── Derived state ────────────────────────────────────────────────────────────
  const MODES: {
    key: ActionMode;
    label: string;
    sublabel: string;
    icon: React.ReactNode;
  }[] = [
    {
      key: "withdraw_feth",
      label: "Claim FETH",
      sublabel: "Alice reveals secret",
      icon: <RiMoneyDollarCircleLine size={13} />,
    },
    {
      key: "withdraw_fbtc",
      label: "Claim fBTC",
      sublabel: "Bob uses revealed secret",
      icon: <RiArrowRightLine size={13} />,
    },
    {
      key: "refund_fbtc",
      label: "Refund fBTC",
      sublabel: "Alice, if order expired",
      icon: <RiRefund2Line size={13} />,
    },
    {
      key: "refund_feth",
      label: "Refund FETH",
      sublabel: "Bob, if Alice vanished",
      icon: <RiRefund2Line size={13} />,
    },
  ];

  const canAct = () => {
    if (!orderStatus || orderStatus.isWithdrawn || orderStatus.isRefunded)
      return false;
    if (mode === "withdraw_feth") return !orderStatus.isExpired && !!secret;
    if (mode === "withdraw_fbtc") return orderStatus.secretRevealed;
    if (mode === "refund_fbtc")
      return (
        orderStatus.isExpired &&
        !orderStatus.swapInitiated
      );
    if (mode === "refund_feth") return orderStatus.isExpired;
    return false;
  };

  const statusMsg = (() => {
    if (!orderStatus) return null;
    if (orderStatus.isWithdrawn)
      return { text: "Already claimed.", color: "#22c55e" };
    if (orderStatus.isRefunded)
      return { text: "Already refunded.", color: "#22c55e" };
    if (mode === "withdraw_feth" && orderStatus.isExpired)
      return {
        text: "FETH order expired — use Refund FETH instead.",
        color: "#f87171",
      };
    if (mode === "withdraw_fbtc" && !orderStatus.secretRevealed)
      return {
        text: "Secret not yet revealed. Wait for Alice to claim the FETH (withdrawFETH) first.",
        color: "#f59e0b",
      };
    if (mode === "withdraw_fbtc" && orderStatus.secretRevealed)
      return {
        text: "Secret is on-chain! You can claim your fBTC.",
        color: "#22c55e",
      };
    if (mode === "refund_fbtc" && orderStatus.swapInitiated)
      return {
        text: "The secret was already revealed — fBTC can't be refunded; Bob will claim it.",
        color: "#f87171",
      };
    if (mode === "refund_fbtc" && !orderStatus.isExpired)
      return { text: "Order hasn't expired yet.", color: "#f59e0b" };
    if (mode === "refund_feth" && !orderStatus.isExpired)
      return { text: "Order hasn't expired yet.", color: "#f59e0b" };
    return null;
  })();

  const executeAction = () => {
    if (mode === "withdraw_feth") handleWithdrawFeth();
    else if (mode === "withdraw_fbtc") handleWithdrawFbtc();
    else if (mode === "refund_fbtc") handleRefundFbtc();
    else handleRefundFeth();
  };

  const now = Math.floor(Date.now() / 1000);

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
      {/* Mode tabs */}
      <div
        style={{
          display: "grid",
          gridTemplateColumns: "1fr 1fr",
          gap: "0.5rem",
        }}
      >
        {MODES.map(({ key, label, sublabel, icon }) => (
          <button
            key={key}
            onClick={() => {
              setMode(key);
              setOrderStatus(null);
              setOrderId("");
            }}
            style={{
              background: mode === key ? "rgba(255,200,0,0.08)" : "#111118",
              border: `1px solid ${mode === key ? "rgba(255,200,0,0.35)" : "#1e1e2e"}`,
              borderRadius: 8,
              padding: "0.8rem",
              cursor: "pointer",
              transition: "all 0.15s",
              textAlign: "left",
            }}
          >
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: "0.4rem",
                color: mode === key ? "#ffc800" : "#555",
                fontSize: "0.72rem",
                fontWeight: 700,
                marginBottom: "0.2rem",
              }}
            >
              {icon} {label}
            </div>
            <div
              style={{
                color: "#2a2a3a",
                fontSize: "0.58rem",
                letterSpacing: "0.08em",
              }}
            >
              {sublabel}
            </div>
          </button>
        ))}
      </div>

      <HintBox mode={mode} />

      {/* Claimable FETH */}
      {mode === "withdraw_feth" && (
        <OrderListSection
          title="Your claimable FETH orders"
          scanning={claimFeth.scanning}
          onRefresh={() => claimFeth.scan()}
          connected={!!account}
          emptyText="No claimable orders found for your address"
        >
          {claimFeth.orders.map((o) => {
            const minsLeft = Math.floor((o.expiry - now) / 60);
            return (
              <OrderCard
                key={o.fethOrderId}
                id={o.fethOrderId}
                primaryValue={`${(Number(o.fethAmount) / 1e18).toLocaleString(undefined, { maximumFractionDigits: 6 })} FETH`}
                badgeLabel={
                  minsLeft < 60
                    ? `⚠ ${minsLeft}m left`
                    : `${Math.floor(minsLeft / 60)}h left`
                }
                badgeColor={minsLeft < 60 ? "#f87171" : "#555"}
                subLabel={
                  orderId === o.fethOrderId ? "✓ selected" : "click to select"
                }
                selected={orderId === o.fethOrderId}
                onClick={() => selectOrder(o.fethOrderId)}
              />
            );
          })}
        </OrderListSection>
      )}

      {/* Claimable fBTC */}
      {mode === "withdraw_fbtc" && (
        <OrderListSection
          title="Your claimable fBTC orders"
          scanning={claimFbtc.scanning}
          onRefresh={() => claimFbtc.scan()}
          connected={!!account}
          emptyText="No claimable fBTC orders — Alice may not have revealed her secret yet"
        >
          {claimFbtc.orders.map((o) => (
            <OrderCard
              key={o.fbtcOrderId}
              id={o.fbtcOrderId}
              primaryValue={`${Number(o.fbtcAmount).toLocaleString()} sat fBTC`}
              badgeLabel="✓ secret revealed"
              badgeColor="#22c55e"
              subLabel={
                now >= o.expiry
                  ? "expired"
                  : `expires ${new Date(o.expiry * 1000).toLocaleTimeString()}`
              }
              selected={orderId === o.fbtcOrderId}
              onClick={() => selectOrder(o.fbtcOrderId)}
            />
          ))}
        </OrderListSection>
      )}

      {/* Refundable fBTC */}
      {mode === "refund_fbtc" && (
        <OrderListSection
          title="Your expired fBTC orders"
          scanning={refundFbtc.scanning}
          onRefresh={() => refundFbtc.scan()}
          connected={!!account}
          emptyText="No refundable fBTC orders found"
        >
          {refundFbtc.orders.map((o) => {
            const agoMins = Math.floor((now - o.expiry) / 60);
            const agoLabel =
              agoMins < 60
                ? `${agoMins}m ago`
                : `${Math.floor(agoMins / 60)}h ago`;
            return (
              <OrderCard
                key={o.fbtcOrderId}
                id={o.fbtcOrderId}
                primaryValue={`${Number(o.fbtcAmount).toLocaleString()} sat fBTC`}
                badgeLabel="✓ eligible for refund"
                badgeColor="#22c55e"
                subLabel={`expired ${agoLabel}`}
                selected={orderId === o.fbtcOrderId}
                onClick={() => selectOrder(o.fbtcOrderId)}
              />
            );
          })}
        </OrderListSection>
      )}

      {/* Refundable FETH */}
      {mode === "refund_feth" && (
        <OrderListSection
          title="Your expired FETH orders"
          scanning={refundFeth.scanning}
          onRefresh={() => refundFeth.scan()}
          connected={!!account}
          emptyText="No refundable FETH orders found"
        >
          {refundFeth.orders.map((o) => {
            const agoMins = Math.floor((now - o.expiry) / 60);
            const agoLabel =
              agoMins < 60
                ? `${agoMins}m ago`
                : `${Math.floor(agoMins / 60)}h ago`;
            return (
              <OrderCard
                key={o.fethOrderId}
                id={o.fethOrderId}
                primaryValue={`${(Number(o.fethAmount) / 1e18).toLocaleString(undefined, { maximumFractionDigits: 6 })} FETH`}
                badgeLabel="✓ eligible for refund"
                badgeColor="#22c55e"
                subLabel={`expired ${agoLabel}`}
                selected={orderId === o.fethOrderId}
                onClick={() => selectOrder(o.fethOrderId)}
              />
            );
          })}
        </OrderListSection>
      )}

      <OrderLookup
        mode={mode}
        orderId={orderId}
        onOrderIdChange={setOrderId}
        onLookup={lookupOrder}
        loading={lookupLoading}
        orderStatus={orderStatus}
        statusMsg={statusMsg}
      />

      {mode === "withdraw_feth" && (
        <SecretInput
          secret={secret}
          onSecretChange={setSecret}
          onFileLoad={loadSecretFromFile}
        />
      )}

      <button
        onClick={executeAction}
        disabled={!canAct() || actionLoading || !account}
        style={btnPrimary(!!(canAct() && !actionLoading && account))}
      >
        {actionLoading ? (
          <>
            <FaSpinner
              size={13}
              style={{ animation: "spin 1s linear infinite" }}
            />{" "}
            Processing…
          </>
        ) : (
          <>
            {MODES.find((m) => m.key === mode)?.icon}{" "}
            {MODES.find((m) => m.key === mode)?.label}
          </>
        )}
      </button>

      {!account && (
        <p
          style={{
            color: "#f59e0b",
            fontSize: "0.65rem",
            textAlign: "center",
            margin: 0,
          }}
        >
          Connect your wallet to act on orders
        </p>
      )}
    </div>
  );
}

// ── Styles ────────────────────────────────────────────────────────────────────

const styles = {
  section: {
    background: "#111118",
    border: "1px solid #1e1e2e",
    borderRadius: 10,
    padding: "1.1rem 1.2rem",
    display: "flex",
    flexDirection: "column",
    gap: "0.65rem",
  } as React.CSSProperties,

  sectionLabel: {
    color: "#3a3a4a",
    fontSize: "0.6rem",
    letterSpacing: "0.15em",
    textTransform: "uppercase",
  } as React.CSSProperties,

  emptyState: {
    color: "#2a2a3a",
    fontSize: "0.68rem",
    textAlign: "center",
    padding: "1rem 0",
    letterSpacing: "0.06em",
  } as React.CSSProperties,

  uploadLabel: {
    display: "flex",
    alignItems: "center",
    justifyContent: "center",
    gap: "0.5rem",
    padding: "0.65rem",
    border: "1px dashed #1e1e2e",
    borderRadius: 8,
    color: "#3a3a4a",
    fontSize: "0.68rem",
    cursor: "pointer",
    letterSpacing: "0.08em",
    transition: "border-color 0.2s",
  } as React.CSSProperties,
};
