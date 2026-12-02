import { useCallback, useState } from "react";
import { toast } from "react-toastify";
import {
  FaSpinner,
  FaBitcoin,
  FaDownload,
  FaFaucet,
  FaCopy,
  FaCheck,
  FaRedo,
} from "react-icons/fa";
import { RiShieldKeyholeFill, RiEyeOffFill } from "react-icons/ri";
import { poseidon2Hash } from "@zkpassport/poseidon2";
import { requestFaucet } from "@qorechain/sdk";
import { parseUnits } from "viem";
import {
  type DepositStep,
  NotePreview,
  StepRow,
  btnGhost,
  btnPrimary,
} from "./shared";
import { encryptNote } from "../../qore/encrypt";
import { BACKEND_URL, BTC_DENOMINATION, CONTRACT_ADDRESS, FIELD_MODULUS, NETWORK } from "../../qore/config";
import { ERC20_ABI } from "../../qore/abi";
import { erc20Allowance, loadTokens, toBytes32 } from "../../qore/clients";
import { explainError } from "../../qore/errors";
import { randomFieldHex } from "../../qore/format";
import { sendTx } from "../../qore/tx";
import { useWallet } from "../../qore/wallet";

const MINT_AMOUNT = parseUnits("1000", 8); // 1,000 fBTC of test tokens

async function pinToIPFS(encrypted: string): Promise<string> {
  const res = await fetch(`${BACKEND_URL}/pin`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ encrypted }),
  });
  const data = await res.json();
  if (!res.ok) throw new Error(data.error ?? "Failed to pin to IPFS");
  return data.cid;
}

interface DepositTabProps {
  payoutDisplay: string;
}

export default function DepositTab({ payoutDisplay }: DepositTabProps) {
  const { address, walletClient } = useWallet();
  const account = walletClient;

  const [step, setStep] = useState<DepositStep>(1);
  const [nullifier, setNullifier] = useState("");
  const [secret, setSecret] = useState("");
  const [commitment, setCommitment] = useState("");
  const [noteReady, setNoteReady] = useState(false);
  const [approveLoading, setApproveLoading] = useState(false);
  const [depositLoading, setDepositLoading] = useState(false);
  const [mintLoading, setMintLoading] = useState(false);
  const [ipfsRetryLoading, setIpfsRetryLoading] = useState(false);
  const BTCDenomination = Number(BTC_DENOMINATION);
  const [cid, setCid] = useState("");
  const [cidCopied, setCidCopied] = useState(false);

  const denomDisplay = (BTCDenomination / 1e8).toLocaleString(undefined, { maximumFractionDigits: 8 });

  const generateNote = useCallback(() => {
    // field elements must be < BN254 modulus (31 random bytes always is)
    const n = randomFieldHex();
    const s = randomFieldHex();
    const c = poseidon2Hash([BigInt(n), BigInt(s)]);
    if (c >= FIELD_MODULUS) return;
    setNullifier(n);
    setSecret(s);
    setCommitment("0x" + c.toString(16));
    setNoteReady(true);
    setStep(2);
  }, []);

  // ── Recovery file: CID + which wallet encrypted it ───────────────────────
  const downloadRecoveryFile = useCallback(() => {
    if (!cid) return;
    const recovery = JSON.stringify(
      {
        cid,
        encrypted_with: address,
        scheme: "QoreSeal ML-KEM-1024 + X25519 (key derived from wallet signature)",
        instructions:
          "In the Withdraw tab, paste this CID and connect the wallet above to decrypt your note.",
      },
      null,
      2,
    );
    const blob = new Blob([recovery], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `umbra-recovery-${Date.now()}.json`;
    a.click();
    URL.revokeObjectURL(url);
    toast.success("Recovery file saved!");
  }, [cid, address]);

  const copyCid = useCallback(() => {
    if (!cid) return;
    navigator.clipboard.writeText(cid);
    setCidCopied(true);
    setTimeout(() => setCidCopied(false), 2000);
  }, [cid]);

  /** Test fBTC: try the token's public `mint`, then its `faucet()`; also ask the network faucet for gas. */
  const handleMint = async () => {
    if (!account || !address) return toast.error("Connect your wallet.");
    setMintLoading(true);
    const toastId = toast.loading("Requesting test fBTC…");
    try {
      const t = await loadTokens();
      let done = false;
      for (const attempt of [
        { abi: ERC20_ABI, functionName: "mint", args: [address, MINT_AMOUNT] },
        { abi: ERC20_ABI, functionName: "faucet", args: [] },
      ]) {
        try {
          await sendTx({ walletClient: account, address: t.fbtc.address, ...attempt, skipPreflight: true } as any);
          done = true;
          break;
        } catch { /* try next entrypoint */ }
      }
      if (!done) {
        try {
          await requestFaucet(NETWORK, address);
          toast.update(toastId, { render: "Gas faucet requested. fBTC isn't publicly mintable here — use the QoreChain faucet for fBTC.", isLoading: false, type: "info", autoClose: 6000 });
          return;
        } catch {
          throw new Error("fBTC has no public mint/faucet on this deployment. Get test tokens from the QoreChain testnet faucet.");
        }
      }
      toast.update(toastId, {
        render: "Test fBTC minted to your wallet!",
        isLoading: false, type: "success", autoClose: 5000,
      });
    } catch (err: any) {
      toast.update(toastId, { render: explainError(err), isLoading: false, type: "error", autoClose: 6000 });
    } finally {
      setMintLoading(false);
    }
  };

  const handleApprove = async () => {
    if (!account || !address) return toast.error("Connect your wallet.");
    setApproveLoading(true);
    try {
      const t = await loadTokens();
      const allowance = await erc20Allowance(t.fbtc.address, address, CONTRACT_ADDRESS);
      if (allowance >= BTC_DENOMINATION) {
        toast.info("Allowance already sufficient, skipping approve.");
        setStep(3);
        return;
      }
      await sendTx({
        walletClient: account, address: t.fbtc.address, abi: ERC20_ABI as any,
        functionName: "approve", args: [CONTRACT_ADDRESS, BTC_DENOMINATION], skipPreflight: true,
      });
      toast.success("fBTC approved!");
      setStep(3);
    } catch (err: any) {
      toast.error(explainError(err));
    } finally {
      setApproveLoading(false);
    }
  };

  const handleDeposit = async () => {
    if (!account || !address || !commitment) return;
    setDepositLoading(true);
    try {
      await sendTx({ walletClient: account, functionName: "deposit", args: [toBytes32(commitment)] });
      toast.success("Deposited into Umbra pool!");

      // Encrypt (QoreSeal) and pin — non-blocking
      try {
        const encrypted = await encryptNote(account, address, { nullifier, secret, commitment });
        const ipfsCid = await pinToIPFS(encrypted);
        setCid(ipfsCid);
        toast.success("Note sealed (ML-KEM-1024) and pinned to IPFS!");
      } catch (ipfsErr: any) {
        toast.warning(
          "Deposit succeeded but IPFS pin failed — stay on this page and retry.",
        );
        console.error("IPFS pin error:", ipfsErr?.message);
      }

      setStep(4);
    } catch (err: any) {
      toast.error(explainError(err));
    } finally {
      setDepositLoading(false);
    }
  };

  const handleIpfsRetry = async () => {
    if (!account || !address || !nullifier || !secret || !commitment) return;
    setIpfsRetryLoading(true);
    try {
      const encrypted = await encryptNote(account, address, { nullifier, secret, commitment });
      const ipfsCid = await pinToIPFS(encrypted);
      setCid(ipfsCid);
      toast.success("Note sealed and pinned to IPFS!");
    } catch (err: any) {
      toast.error("Retry failed — " + (err?.message ?? "unknown error"));
    } finally {
      setIpfsRetryLoading(false);
    }
  };

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
      {/* Faucet card */}
      <div
        style={{
          background: "#111118",
          border: "1px solid #1e1e2e",
          borderRadius: 10,
          padding: "1rem 1.2rem",
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          gap: "1rem",
        }}
      >
        <div
          style={{ display: "flex", flexDirection: "column", gap: "0.25rem" }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: "0.5rem" }}>
            <FaBitcoin size={12} color="#f7931a" />
            <span
              style={{ color: "#aaa", fontSize: "0.72rem", fontWeight: 700 }}
            >
              Need test fBTC?
            </span>
          </div>
          <span
            style={{ color: "#3a3a4a", fontSize: "0.62rem", lineHeight: 1.6 }}
          >
            Mints {Number(MINT_AMOUNT).toLocaleString()} sat · Sepolia only ·
            free
          </span>
        </div>
        <button
          onClick={handleMint}
          disabled={mintLoading || !address}
          style={{
            background:
              mintLoading || !address ? "transparent" : "rgba(247,147,26,0.1)",
            color: mintLoading || !address ? "#2a2a3a" : "#f7931a",
            border: `1px solid ${mintLoading || !address ? "#1e1e2e" : "rgba(247,147,26,0.35)"}`,
            borderRadius: 8,
            padding: "0.55rem 1rem",
            fontSize: "0.72rem",
            fontFamily: "'DM Mono', monospace",
            fontWeight: 700,
            cursor: mintLoading || !address ? "not-allowed" : "pointer",
            display: "flex",
            alignItems: "center",
            gap: "0.45rem",
            whiteSpace: "nowrap",
            transition: "all 0.2s",
            flexShrink: 0,
          }}
        >
          {mintLoading ? (
            <FaSpinner
              size={11}
              style={{ animation: "spin 1s linear infinite" }}
            />
          ) : (
            <FaFaucet size={11} />
          )}
          {mintLoading ? "Minting…" : "Mint fBTC"}
        </button>
      </div>

      {/* Step progress */}
      <div
        style={{
          background: "#111118",
          border: "1px solid #1e1e2e",
          borderRadius: 10,
          padding: "1.1rem 1.25rem",
          display: "flex",
          flexDirection: "column",
          gap: "0.85rem",
        }}
      >
        <StepRow
          n={1}
          label="Generate your note (nullifier + secret)"
          done={step > 1}
          active={step === 1}
        />
        <StepRow
          n={2}
          label="Approve pool"
          done={step > 2}
          active={step === 2}
        />
        <StepRow
          n={3}
          label="Deposit into Merkle tree"
          done={step > 3}
          active={step === 3}
        />
        <StepRow
          n={4}
          label="Save recovery file"
          done={step === 4}
          active={step === 4}
        />
      </div>

      {/* Step 1 */}
      {step === 1 && (
        <div
          style={{
            background: "#111118",
            border: "1px solid #1e1e2e",
            borderRadius: 10,
            padding: "1.25rem",
          }}
        >
          <div
            style={{
              display: "flex",
              alignItems: "flex-start",
              gap: "0.75rem",
              background: "rgba(255,200,0,0.04)",
              border: "1px solid rgba(255,200,0,0.1)",
              borderRadius: 8,
              padding: "0.85rem",
              marginBottom: "1rem",
            }}
          >
            <RiEyeOffFill
              size={14}
              color="#ffc800"
              style={{ flexShrink: 0, marginTop: 1 }}
            />
            <p
              style={{
                color: "#555",
                fontSize: "0.68rem",
                lineHeight: 1.75,
                margin: 0,
              }}
            >
              Your <span style={{ color: "#ffc800" }}>nullifier</span> and{" "}
              <span style={{ color: "#ffc800" }}>secret</span> are generated
              locally and never leave your browser. The commitment hash is what
              goes on-chain.
            </p>
          </div>
          <button
            onClick={generateNote}
            disabled={!address}
            style={btnPrimary(!!address)}
          >
            Generate Note
          </button>
          {!address && (
            <p
              style={{
                color: "#f59e0b",
                fontSize: "0.65rem",
                textAlign: "center",
                marginTop: "0.5rem",
              }}
            >
              Connect wallet first
            </p>
          )}
        </div>
      )}

      {/* Step 2 */}
      {step === 2 && noteReady && (
        <div
          style={{
            background: "#111118",
            border: "1px solid #1e1e2e",
            borderRadius: 10,
            padding: "1.25rem",
            display: "flex",
            flexDirection: "column",
            gap: "0.85rem",
          }}
        >
          <NotePreview
            nullifier={nullifier}
            secret={secret}
            commitment={commitment}
          />
          <button
            onClick={handleApprove}
            disabled={approveLoading}
            style={btnPrimary(!approveLoading)}
          >
            {approveLoading ? (
              <>
                <FaSpinner
                  size={13}
                  style={{ animation: "spin 1s linear infinite" }}
                />{" "}
                Approving…
              </>
            ) : (
              <>
                <FaBitcoin size={13} /> Approve {BTCDenomination / 10 ** 8} fBTC
              </>
            )}
          </button>
        </div>
      )}

      {/* Step 3 */}
      {step === 3 && (
        <div
          style={{
            background: "#111118",
            border: "1px solid #1e1e2e",
            borderRadius: 10,
            padding: "1.25rem",
            display: "flex",
            flexDirection: "column",
            gap: "0.85rem",
          }}
        >
          <div
            style={{
              background: "#0a0a0f",
              border: "1px solid #1e1e2e",
              borderRadius: 8,
              padding: "0.85rem",
              display: "flex",
              justifyContent: "space-between",
              alignItems: "center",
            }}
          >
            <div>
              <div
                style={{
                  color: "#2a2a3a",
                  fontSize: "0.6rem",
                  letterSpacing: "0.12em",
                  textTransform: "uppercase",
                  marginBottom: "0.25rem",
                }}
              >
                You send
              </div>
              <div style={{ color: "#fff", fontSize: "1rem", fontWeight: 700 }}>
                {denomDisplay} fBTC
              </div>
            </div>
            <div style={{ textAlign: "right" }}>
              <div
                style={{
                  color: "#2a2a3a",
                  fontSize: "0.6rem",
                  letterSpacing: "0.12em",
                  textTransform: "uppercase",
                  marginBottom: "0.25rem",
                }}
              >
                You receive
              </div>
              <div
                style={{ color: "#ffc800", fontSize: "1rem", fontWeight: 700 }}
              >
                {payoutDisplay}
              </div>
            </div>
          </div>
          <button
            onClick={handleDeposit}
            disabled={depositLoading}
            style={btnPrimary(!depositLoading)}
          >
            {depositLoading ? (
              <>
                <FaSpinner
                  size={13}
                  style={{ animation: "spin 1s linear infinite" }}
                />{" "}
                Depositing…
              </>
            ) : (
              <>
                <RiShieldKeyholeFill size={14} /> Deposit into Pool
              </>
            )}
          </button>
          <p
            style={{
              color: "#2a2a3a",
              fontSize: "0.65rem",
              textAlign: "center",
              margin: 0,
              letterSpacing: "0.06em",
            }}
          >
            Your commitment is inserted into the Merkle tree · no link to your
            address
          </p>
        </div>
      )}

      {/* Step 4 — Done */}
      {step === 4 && (
        <div
          style={{
            background: "rgba(255,200,0,0.04)",
            border: "1px solid rgba(255,200,0,0.18)",
            borderRadius: 10,
            padding: "2rem 1.5rem",
            textAlign: "center",
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            gap: "0.85rem",
          }}
        >
          <RiShieldKeyholeFill size={30} color="#ffc800" />
          <div
            style={{
              color: "#ffc800",
              fontWeight: 900,
              fontSize: "1rem",
              letterSpacing: "0.05em",
            }}
          >
            Deposited into Umbra
          </div>
          <div style={{ color: "#555", fontSize: "0.72rem", lineHeight: 1.7 }}>
            Your note is your key to withdraw. Use the Withdraw tab from any
            wallet — no link will ever appear on-chain.
          </div>

          {cid ? (
            /* ── IPFS success ── */
            <div
              style={{
                width: "100%",
                background: "#0a0a0f",
                border: "1px solid rgba(255,200,0,0.2)",
                borderRadius: 8,
                padding: "1rem",
                display: "flex",
                flexDirection: "column",
                gap: "0.65rem",
                textAlign: "left",
              }}
            >
              <div
                style={{
                  color: "#3a3a4a",
                  fontSize: "0.58rem",
                  letterSpacing: "0.14em",
                  textTransform: "uppercase",
                }}
              >
                IPFS CID — your encrypted note
              </div>
              <div
                style={{ display: "flex", alignItems: "center", gap: "0.5rem" }}
              >
                <div
                  style={{
                    flex: 1,
                    color: "#ffc800",
                    fontSize: "0.65rem",
                    fontFamily: "'DM Mono', monospace",
                    wordBreak: "break-all",
                    lineHeight: 1.6,
                  }}
                >
                  {cid}
                </div>
                <button
                  onClick={copyCid}
                  style={{
                    background: "transparent",
                    border: "1px solid #2a2a3a",
                    borderRadius: 6,
                    padding: "0.4rem 0.6rem",
                    color: cidCopied ? "#22c55e" : "#555",
                    cursor: "pointer",
                    flexShrink: 0,
                    transition: "all 0.15s",
                  }}
                >
                  {cidCopied ? <FaCheck size={11} /> : <FaCopy size={11} />}
                </button>
              </div>

              <div
                style={{
                  background: "#111118",
                  border: "1px solid #1e1e2e",
                  borderRadius: 6,
                  padding: "0.55rem 0.75rem",
                }}
              >
                <div
                  style={{
                    color: "#2a2a3a",
                    fontSize: "0.55rem",
                    letterSpacing: "0.14em",
                    textTransform: "uppercase",
                    marginBottom: "0.25rem",
                  }}
                >
                  Encrypted with
                </div>
                <div
                  style={{
                    color: "#555",
                    fontSize: "0.62rem",
                    fontFamily: "'DM Mono', monospace",
                    wordBreak: "break-all",
                  }}
                >
                  {address}
                </div>
              </div>

              <div
                style={{
                  color: "#2a2a3a",
                  fontSize: "0.58rem",
                  lineHeight: 1.65,
                }}
              >
                Only this wallet can decrypt the note. To withdraw from a
                different wallet, connect this wallet first to decrypt, copy the
                note, then switch.
              </div>

              <button
                onClick={downloadRecoveryFile}
                style={{ ...btnGhost, marginTop: "0.15rem" }}
              >
                <FaDownload size={11} />
                Download umbra-recovery.json
              </button>
            </div>
          ) : (
            /* ── IPFS failed — retry only, no plaintext fallback ── */
            <div
              style={{
                width: "100%",
                background: "#0a0a0f",
                border: "1px solid rgba(248,113,113,0.2)",
                borderRadius: 8,
                padding: "1rem",
                display: "flex",
                flexDirection: "column",
                gap: "0.65rem",
                textAlign: "left",
              }}
            >
              <div
                style={{
                  color: "#f87171",
                  fontSize: "0.65rem",
                  lineHeight: 1.65,
                }}
              >
                ⚠ IPFS pin failed — your deposit is safe but the note is not
                backed up yet. Do not close this page. Retry to encrypt and pin
                your note.
              </div>
              <button
                onClick={handleIpfsRetry}
                disabled={ipfsRetryLoading}
                style={btnPrimary(!ipfsRetryLoading)}
              >
                {ipfsRetryLoading ? (
                  <>
                    <FaSpinner
                      size={13}
                      style={{ animation: "spin 1s linear infinite" }}
                    />{" "}
                    Retrying…
                  </>
                ) : (
                  <>
                    <FaRedo size={12} /> Retry IPFS pin
                  </>
                )}
              </button>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
