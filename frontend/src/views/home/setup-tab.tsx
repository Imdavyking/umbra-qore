import { useState } from "react";
import { toast } from "react-toastify";
import { bytesToHex, isAddress, type Address } from "viem";
import { FaSpinner } from "react-icons/fa";
import { RiShieldKeyholeFill, RiKey2Line, RiWindowLine } from "react-icons/ri";
import { btnGhost, btnPrimary, inputStyle } from "./shared";
import {
  CONTRACT_ADDRESS,
  COSMOS_CHAIN_ID,
  EVM_CHAIN_ID,
  NETWORK,
  NETWORK_NAME,
} from "../../qore/config";
import { explainError } from "../../qore/errors";
import { shortenAddress } from "../../qore/format";
import { usePoll } from "../../qore/hooks";
import {
  closeWindow,
  getWindow,
  openWindow,
  registerPqcKey,
  windowBudgetUqor,
  type NativeSigner,
} from "../../qore/native";
import { registerKemKey } from "../../qore/kem";
import { usePqc, type KeySource } from "../../qore/pqc";
import { useWallet } from "../../qore/wallet";

const card: React.CSSProperties = {
  background: "#111118",
  border: "1px solid #1e1e2e",
  borderRadius: 10,
  padding: "1.1rem 1.2rem",
  display: "flex",
  flexDirection: "column",
  gap: "0.7rem",
};
const label: React.CSSProperties = {
  color: "#3a3a4a",
  fontSize: "0.6rem",
  letterSpacing: "0.15em",
  textTransform: "uppercase",
};
const small: React.CSSProperties = {
  color: "#555",
  fontSize: "0.66rem",
  lineHeight: 1.8,
  margin: 0,
};

function Row({
  k,
  v,
  good,
}: {
  k: string;
  v: React.ReactNode;
  good?: boolean;
}) {
  return (
    <div
      style={{
        display: "flex",
        justifyContent: "space-between",
        gap: "1rem",
        fontSize: "0.68rem",
      }}
    >
      <span style={{ color: "#3a3a4a" }}>{k}</span>
      <span
        style={{
          color: good === undefined ? "#aaa" : good ? "#22c55e" : "#f59e0b",
          textAlign: "right",
          wordBreak: "break-all",
        }}
      >
        {v}
      </span>
    </div>
  );
}

export default function SetupTab() {
  const { address, walletClient } = useWallet();
  const {
    keys,
    onChain,
    localKey,
    keyMatchesChain,
    loadKey,
    forgetKey,
    refreshStatus,
  } = usePqc();
  const status = address ? onChain[address.toLowerCase()] : undefined;

  // ── key import ──
  const [importAddr, setImportAddr] = useState("");
  const [source, setSource] = useState<KeySource>("wallet");
  const [secretIn, setSecretIn] = useState("");
  const [busy, setBusy] = useState<string | null>(null);

  const targetAddr = (source === "wallet" ? address : importAddr.trim()) as
    | Address
    | undefined;

  const doRegisterKem = async () => {
    if (!address || !localKey || !walletClient)
      return toast.error(
        "Connect your wallet and load your ML-DSA-87 key first.",
      );
    setBusy("kem");
    const id = toast.loading("Registering QoreSeal encryption key…");
    try {
      const r = await registerKemKey(signer(), address, localKey, walletClient);
      toast.update(id, {
        render: `Encryption key registered! tx ${r.transactionHash.slice(0, 10)}…`,
        type: "success",
        isLoading: false,
        autoClose: 6000,
      });
    } catch (e) {
      toast.update(id, {
        render: explainError(e),
        type: "error",
        isLoading: false,
        autoClose: 8000,
      });
    } finally {
      setBusy(null);
      setMnemonic("");
    }
  };

  const doLoad = async () => {
    if (!targetAddr || !isAddress(targetAddr))
      return toast.error("Enter a valid address.");
    setBusy("load");
    try {
      await loadKey(targetAddr, source, secretIn);
      setSecretIn("");
      toast.success(`ML-DSA-87 key loaded for ${shortenAddress(targetAddr)}.`);
    } catch (e) {
      toast.error(explainError(e));
    } finally {
      setBusy(null);
    }
  };

  // ── native lane signer ──
  const [signerKind, setSignerKind] = useState<"keplr" | "leap" | "mnemonic">(
    "keplr",
  );
  const [mnemonic, setMnemonic] = useState("");
  const signer = (): NativeSigner =>
    signerKind === "mnemonic"
      ? { kind: "mnemonic", mnemonic }
      : { kind: "keplr", wallet: signerKind };

  const doRegister = async () => {
    if (!address || !localKey)
      return toast.error("Load a key for your wallet first.");
    setBusy("register");
    const id = toast.loading(
      "Registering ML-DSA-87 key (with proof of possession)…",
    );
    try {
      const r = await registerPqcKey(signer(), address, localKey);
      await refreshStatus(address);
      toast.update(id, {
        render: r.alreadyRegistered
          ? "Key already registered on-chain."
          : `Registered! tx ${r.txHash?.slice(0, 10)}…`,
        type: "success",
        isLoading: false,
        autoClose: 6000,
      });
    } catch (e) {
      toast.update(id, {
        render: explainError(e),
        type: "error",
        isLoading: false,
        autoClose: 8000,
      });
    } finally {
      setBusy(null);
      setMnemonic("");
    }
  };

  // ── EVM window ──
  const { data: win, refetch: refetchWin } = usePoll(
    async () =>
      address ? getWindow(address).catch(() => undefined) : undefined,
    [address],
    12000,
    !!address,
  );
  const [blocks, setBlocks] = useState(7200);
  const [maxTxs, setMaxTxs] = useState(20);
  const [gasPerTx, setGasPerTx] = useState(8_000_000);
  const [scoped, setScoped] = useState(true);
  const { data: budget } = usePoll(
    () => windowBudgetUqor({ maxTxs, gasPerTx: BigInt(gasPerTx) }),
    [maxTxs, gasPerTx],
    60000,
  );

  const doOpen = async () => {
    if (!address || !localKey)
      return toast.error(
        "Load your ML-DSA-87 key first (the window message is hybrid-signed).",
      );
    setBusy("window");
    const id = toast.loading("Opening EVM window…");
    try {
      await openWindow(signer(), address, localKey, {
        blocks,
        maxTxs,
        gasPerTx: BigInt(gasPerTx),
        scoped,
      });
      refetchWin();
      toast.update(id, {
        render: "EVM window opened.",
        type: "success",
        isLoading: false,
        autoClose: 5000,
      });
    } catch (e) {
      toast.update(id, {
        render: explainError(e),
        type: "error",
        isLoading: false,
        autoClose: 8000,
      });
    } finally {
      setBusy(null);
      setMnemonic("");
    }
  };
  const doClose = async () => {
    if (!address || !localKey) return;
    setBusy("close");
    try {
      await closeWindow(signer(), address, localKey);
      refetchWin();
      toast.success("EVM window closed.");
    } catch (e) {
      toast.error(explainError(e));
    } finally {
      setBusy(null);
      setMnemonic("");
    }
  };

  const signerBlock = (
    <div style={card}>
      <div style={label}>
        Native-lane signer (for registration &amp; window)
      </div>
      <p style={small}>
        These two actions are Cosmos-lane transactions, so a plain EVM wallet
        can't sign them. Use Keplr / Leap (same key as your EVM account) or
        paste the account mnemonic — it is used once in this tab and never
        stored or sent anywhere.
      </p>
      <div
        style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr", gap: 4 }}
      >
        {(["keplr", "leap", "mnemonic"] as const).map((k) => (
          <button
            key={k}
            type="button"
            onClick={() => setSignerKind(k)}
            style={{
              ...btnGhost,
              marginTop: 0,
              color: signerKind === k ? "#ffc800" : "#555",
              borderColor: signerKind === k ? "#ffc80055" : "#1e1e2e",
            }}
          >
            {k}
          </button>
        ))}
      </div>
      {signerKind === "mnemonic" && (
        <input
          type="password"
          autoComplete="off"
          value={mnemonic}
          onChange={(e) => setMnemonic(e.target.value)}
          placeholder="12/24-word mnemonic (testnet accounts only)"
          style={inputStyle}
        />
      )}
    </div>
  );

  const ready = !!address;

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
      <div
        style={{
          ...card,
          flexDirection: "row",
          alignItems: "flex-start",
          background: "rgba(255,200,0,0.04)",
          border: "1px solid rgba(255,200,0,0.1)",
        }}
      >
        <RiShieldKeyholeFill
          size={16}
          color="#ffc800"
          style={{ flexShrink: 0, marginTop: 2 }}
        />
        <p style={small}>
          Umbra on QoreChain needs your account to have a{" "}
          <b style={{ color: "#ffc800" }}>registered ML-DSA-87 key</b> (signs
          every withdrawal, swap order and yield action), and a live{" "}
          <b style={{ color: "#ffc800" }}>EVM authorisation window</b> for
          sending the transactions. The Noir/UltraHonk membership proof itself
          is not post-quantum — the PQC layer protects who is authorised.
        </p>
      </div>

      <div style={card}>
        <div style={label}>Network</div>
        <Row k="Network" v={`${NETWORK_NAME} · ${COSMOS_CHAIN_ID}`} />
        <Row k="EVM chain id" v={EVM_CHAIN_ID} />
        <Row k="EVM RPC" v={NETWORK.endpoints.evmRpc} />
        <Row
          k="Umbra contract"
          v={
            NETWORK.explorerUrl ? (
              <a
                href={`${NETWORK.explorerUrl}/address/${CONTRACT_ADDRESS}`}
                target="_blank"
                rel="noreferrer"
                style={{ color: "#ffc800" }}
              >
                {CONTRACT_ADDRESS}
              </a>
            ) : (
              CONTRACT_ADDRESS
            )
          }
        />
      </div>

      {/* 1. key */}
      <div style={card}>
        <div style={{ display: "flex", gap: "0.5rem", alignItems: "center" }}>
          <RiKey2Line size={14} color="#ffc800" />
          <div style={label}>1 · ML-DSA-87 key</div>
        </div>
        <Row
          k="On-chain registration"
          good={!!status?.registered}
          v={
            status?.registered
              ? `registered (alg ${status.algorithmId})`
              : ready
                ? "not registered"
                : "connect wallet"
          }
        />
        <Row
          k="Key loaded in this browser"
          good={!!localKey}
          v={localKey ? "yes" : "no"}
        />
        <Row
          k="Loaded key matches chain"
          good={keyMatchesChain}
          v={
            keyMatchesChain
              ? "✓ match"
              : localKey && status?.registered
                ? "MISMATCH"
                : "—"
          }
        />

        <div
          style={{
            display: "grid",
            gridTemplateColumns: "repeat(4, 1fr)",
            gap: 4,
          }}
        >
          {(
            [
              ["wallet", "From wallet"],
              ["mnemonic", "Mnemonic"],
              ["recovery", "QRC1 code"],
              ["seed", "Seed hex"],
            ] as const
          ).map(([k, l]) => (
            <button
              key={k}
              type="button"
              onClick={() => setSource(k)}
              style={{
                ...btnGhost,
                marginTop: 0,
                padding: "0.5rem 0.2rem",
                color: source === k ? "#ffc800" : "#555",
                borderColor: source === k ? "#ffc80055" : "#1e1e2e",
              }}
            >
              {l}
            </button>
          ))}
        </div>
        {source === "wallet" ? (
          <p style={small}>
            Signs a fixed message with your wallet and derives the ML-DSA-87 key
            from that signature — recoverable any time with the same wallet.
          </p>
        ) : (
          <>
            <input
              value={importAddr}
              onChange={(e) => setImportAddr(e.target.value)}
              placeholder="Address this key belongs to (0x…) — e.g. your withdrawal recipient"
              style={inputStyle}
            />
            <input
              type="password"
              autoComplete="off"
              value={secretIn}
              onChange={(e) => setSecretIn(e.target.value)}
              placeholder={
                source === "mnemonic"
                  ? "mnemonic"
                  : source === "recovery"
                    ? "QRC1-…"
                    : "32-byte seed (0x…)"
              }
              style={inputStyle}
            />
          </>
        )}
        <button
          type="button"
          disabled={!ready || busy === "load"}
          onClick={doLoad}
          style={btnPrimary(ready && busy !== "load")}
        >
          {busy === "load" ? (
            <FaSpinner style={{ animation: "spin 1s linear infinite" }} />
          ) : (
            "Load key"
          )}
        </button>
        <p style={small}>
          Keys are held in this tab's session storage only. Withdraw / swap
          recipients need <i>their own</i> registered key — load it here (the
          signature must verify against the key registered to that exact
          address).
        </p>
        {Object.keys(keys).length > 0 && (
          <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
            {Object.entries(keys).map(([a, k]) => (
              <div
                key={a}
                style={{
                  display: "flex",
                  justifyContent: "space-between",
                  fontSize: "0.62rem",
                  color: "#555",
                }}
              >
                <span>
                  {shortenAddress(a)} · {bytesToHex(k.publicKey).slice(0, 14)}…
                </span>
                <button
                  type="button"
                  onClick={() => forgetKey(a as Address)}
                  style={{
                    background: "none",
                    border: "none",
                    color: "#f87171",
                    cursor: "pointer",
                    fontSize: "0.62rem",
                  }}
                >
                  forget
                </button>
              </div>
            ))}
          </div>
        )}
      </div>

      {signerBlock}

      {/* 2. register */}
      <div style={card}>
        <div style={label}>2 · Register key on-chain</div>
        <p style={small}>
          Broadcasts <code>MsgRegisterPQCKeyV2</code> with a proof of possession
          (the key signs a message naming the chain, your account and the key).
          Idempotent — it never replaces a different registered key.
        </p>
        <button
          type="button"
          disabled={
            !ready || !localKey || busy === "register" || !!status?.registered
          }
          onClick={doRegister}
          style={btnPrimary(
            ready && !!localKey && busy !== "register" && !status?.registered,
          )}
        >
          {busy === "register" ? (
            <FaSpinner style={{ animation: "spin 1s linear infinite" }} />
          ) : status?.registered ? (
            "Already registered ✓"
          ) : (
            "Register ML-DSA-87 key"
          )}
        </button>
      </div>

      {/* 2b. QoreSeal encryption key */}
      <div style={card}>
        <div style={label}>2b · Register QoreSeal encryption key</div>
        <p style={small}>
          Publishes the ML-KEM-1024 public key Umbra already derives for your
          note backups, so others can look it up and seal to your address.
          Hybrid-signed. Registering again replaces the key.
        </p>
        <button
          type="button"
          disabled={!ready || !localKey || busy === "kem"}
          onClick={doRegisterKem}
          style={btnPrimary(ready && !!localKey && busy !== "kem")}
        >
          {busy === "kem" ? (
            <FaSpinner style={{ animation: "spin 1s linear infinite" }} />
          ) : (
            "Register encryption key"
          )}
        </button>
      </div>

      {/* 3. window */}
      <div style={card}>
        <div style={{ display: "flex", gap: "0.5rem", alignItems: "center" }}>
          <RiWindowLine size={14} color="#ffc800" />
          <div style={label}>3 · EVM authorisation window</div>
        </div>
        <Row
          k="Status"
          good={!!win?.live}
          v={win?.found ? (win.live ? "live" : "expired / exhausted") : "none"}
        />
        {win?.found && (
          <>
            <Row k="Remaining txs" v={win.remainingTxs.toString()} />
            <Row k="Remaining blocks" v={win.remainingBlocks.toString()} />
            <Row k="Remaining value (uqor)" v={win.remainingValue.toString()} />
            <Row
              k="Scope"
              v={
                win.allowedTargets.length
                  ? `${win.allowedTargets.length} allowed targets`
                  : win.nativeOnly
                    ? "native transfers only"
                    : "any recipient"
              }
            />
          </>
        )}
        <div
          style={{
            display: "grid",
            gridTemplateColumns: "1fr 1fr 1fr",
            gap: 6,
          }}
        >
          <label style={label}>
            Blocks
            <input
              type="number"
              min={1}
              max={17280}
              value={blocks}
              onChange={(e) => setBlocks(Number(e.target.value))}
              style={inputStyle}
            />
          </label>
          <label style={label}>
            Max txs
            <input
              type="number"
              min={1}
              max={1000}
              value={maxTxs}
              onChange={(e) => setMaxTxs(Number(e.target.value))}
              style={inputStyle}
            />
          </label>
          <label style={label}>
            Gas / tx
            <input
              type="number"
              min={1_000_000}
              step={500_000}
              value={gasPerTx}
              onChange={(e) => setGasPerTx(Number(e.target.value))}
              style={inputStyle}
            />
          </label>
        </div>
        <label
          style={{ ...small, display: "flex", gap: 8, alignItems: "center" }}
        >
          <input
            type="checkbox"
            checked={scoped}
            onChange={(e) => setScoped(e.target.checked)}
          />
          Scope the window to Umbra + fBTC / FETH / fUSD only (
          <code>allowedTargets</code>)
        </label>
        <p style={small}>
          Value budget: {budget ? `${budget} uqor` : "…"} (worst-case gas × fee,
          per tx × {maxTxs}). Note: a token in the allowed list admits{" "}
          <i>any</i> call to it, including <code>approve</code> — keep windows
          short.
        </p>
        <div
          style={{ display: "grid", gridTemplateColumns: "2fr 1fr", gap: 6 }}
        >
          <button
            type="button"
            disabled={!ready || !localKey || busy === "window"}
            onClick={doOpen}
            style={btnPrimary(ready && !!localKey && busy !== "window")}
          >
            {busy === "window" ? (
              <FaSpinner style={{ animation: "spin 1s linear infinite" }} />
            ) : (
              "Open window"
            )}
          </button>
          <button
            type="button"
            disabled={!ready || !localKey || !win?.found || busy === "close"}
            onClick={doClose}
            style={{ ...btnGhost, marginTop: 0 }}
          >
            Close
          </button>
        </div>
      </div>
    </div>
  );
}
