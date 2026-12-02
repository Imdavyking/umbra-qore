import {
  createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode,
} from "react";
import { bytesToHex, hexToBytes, type Address, type Hex } from "viem";
import { precompiles, toQorAddress } from "@qorechain/evm";
import {
  derivePqcCanonical, generatePqcKeypair, pqcKeyFromRecoveryCode, pqcSign, pqcVerify,
  ML_DSA_87_SEED_LENGTH, type PqcKeypair,
} from "@qorechain/sdk";
import { shake256 } from "@qorechain/pqc";
import { publicClient } from "./clients";
import { useWallet } from "./wallet";
import { COSMOS_CHAIN_ID } from "./config";

export interface OnChainKey { registered: boolean; algorithmId: number; pubkey: Hex }
export type KeySource = "wallet" | "mnemonic" | "recovery" | "seed";

const SS_KEY = "umbra:pqc-keys";
const lc = (a: string) => a.toLowerCase();

const load = (): Record<string, { pk: string; sk: string }> => {
  try { return JSON.parse(sessionStorage.getItem(SS_KEY) ?? "{}"); } catch { return {}; }
};
const persist = (keys: Record<string, PqcKeypair>) => {
  try {
    sessionStorage.setItem(SS_KEY, JSON.stringify(
      Object.fromEntries(Object.entries(keys).map(([a, k]) => [a, { pk: bytesToHex(k.publicKey), sk: bytesToHex(k.secretKey) }])),
    ));
  } catch { /* private mode */ }
};

/** Seed for the wallet-derived key: shake256("umbra:pqc:v1|" ‖ personal_sign(msg)). */
const keyMessage = (a: string) =>
  `Umbra · derive my post-quantum (ML-DSA-87) signing key\n\nAccount: ${a}\nChain: ${COSMOS_CHAIN_ID}\n\nOnly sign this on the Umbra app. It never leaves your browser.`;

interface PqcCtx {
  keys: Record<string, PqcKeypair>;
  onChain: Record<string, OnChainKey | undefined>;
  localKey?: PqcKeypair;
  keyMatchesChain: boolean;
  loadKey: (address: Address, source: KeySource, secret?: string) => Promise<PqcKeypair>;
  forgetKey: (address: Address) => void;
  refreshStatus: (address: Address) => Promise<OnChainKey | undefined>;
  /** Sign a 32-byte contract digest with the ML-DSA-87 key registered to `account`. */
  signDigestFor: (account: Address, digest: Hex) => Promise<Hex>;
}
const Ctx = createContext<PqcCtx | null>(null);

export function PqcProvider({ children }: { children: ReactNode }) {
  const { address, walletClient } = useWallet();
  const [keys, setKeys] = useState<Record<string, PqcKeypair>>(() =>
    Object.fromEntries(Object.entries(load()).map(([a, v]) => [a, { publicKey: hexToBytes(v.pk as Hex), secretKey: hexToBytes(v.sk as Hex) }])),
  );
  const [onChain, setOnChain] = useState<Record<string, OnChainKey | undefined>>({});

  const refreshStatus = useCallback(async (a: Address) => {
    try {
      const s = await precompiles.pqcKeyStatus(publicClient, a);
      setOnChain((m) => ({ ...m, [lc(a)]: s }));
      return s;
    } catch {
      setOnChain((m) => ({ ...m, [lc(a)]: undefined }));
      return undefined;
    }
  }, []);

  useEffect(() => { if (address) void refreshStatus(address); }, [address, refreshStatus]);

  const store = useCallback((a: Address, k: PqcKeypair) => {
    setKeys((prev) => { const n = { ...prev, [lc(a)]: k }; persist(n); return n; });
    return k;
  }, []);

  const loadKey = useCallback<PqcCtx["loadKey"]>(async (a, source, secret) => {
    let kp: PqcKeypair;
    if (source === "wallet") {
      if (!walletClient || !address || lc(address) !== lc(a))
        throw new Error("Connect the wallet for this address to derive its key from a signature.");
      const sig = await walletClient.signMessage({ account: address, message: keyMessage(address) });
      const seed = shake256(new Uint8Array([...new TextEncoder().encode("umbra:pqc:v1|"), ...hexToBytes(sig)]), ML_DSA_87_SEED_LENGTH);
      kp = generatePqcKeypair(seed);
    } else if (source === "mnemonic") {
      if (!secret) throw new Error("Enter the mnemonic.");
      kp = derivePqcCanonical(toQorAddress(a), secret.trim());
    } else if (source === "recovery") {
      if (!secret) throw new Error("Enter the QRC1 recovery code.");
      kp = pqcKeyFromRecoveryCode(secret.trim(), toQorAddress(a));
    } else {
      const s = hexToBytes((secret ?? "").trim() as Hex);
      if (s.length !== ML_DSA_87_SEED_LENGTH) throw new Error(`Seed must be ${ML_DSA_87_SEED_LENGTH} bytes of hex.`);
      kp = generatePqcKeypair(s);
    }
    const k = store(a, kp);
    void refreshStatus(a);
    return k;
  }, [walletClient, address, store, refreshStatus]);

  const forgetKey = useCallback((a: Address) => {
    setKeys((prev) => { const n = { ...prev }; delete n[lc(a)]; persist(n); return n; });
  }, []);

  const signDigestFor = useCallback<PqcCtx["signDigestFor"]>(async (account, digest) => {
    let key = keys[lc(account)];
    if (!key && address && lc(account) === lc(address)) key = await loadKey(account, "wallet");
    if (!key) throw new Error(`No ML-DSA-87 key loaded for ${account}. Add it in Setup → PQC key.`);

    const st = (await refreshStatus(account)) ?? onChain[lc(account)];
    if (st && !st.registered) throw new Error(`${account} has no registered ML-DSA-87 key — register it in Setup first.`);
    if (st?.registered && lc(st.pubkey) !== lc(bytesToHex(key.publicKey)))
      throw new Error("The loaded key doesn't match the key registered on-chain for this account. Load the original key in Setup.");

    const msg = hexToBytes(digest);
    const sig = pqcSign(key.secretKey, msg);
    if (!pqcVerify(key.publicKey, msg, sig)) throw new Error("Local ML-DSA-87 self-check failed.");

    // best-effort: ask the chain's pqcVerify precompile before spending gas on the real tx
    try {
      const ok = await precompiles.pqcVerify(publicClient, {
        pubkey: bytesToHex(key.publicKey), signature: bytesToHex(sig), message: digest,
      });
      if (!ok) throw new Error("PRECOMPILE_REJECTED");
    } catch (e: any) {
      if (e?.message === "PRECOMPILE_REJECTED")
        throw new Error("The chain's pqcVerify precompile rejected this signature.");
      /* precompile inactive: continue */
    }
    return bytesToHex(sig);
  }, [keys, address, loadKey, refreshStatus, onChain]);

  const localKey = address ? keys[lc(address)] : undefined;
  const st = address ? onChain[lc(address)] : undefined;
  const keyMatchesChain = !!(localKey && st?.registered && lc(st.pubkey) === lc(bytesToHex(localKey.publicKey)));

  const value = useMemo(
    () => ({ keys, onChain, localKey, keyMatchesChain, loadKey, forgetKey, refreshStatus, signDigestFor }),
    [keys, onChain, localKey, keyMatchesChain, loadKey, forgetKey, refreshStatus, signDigestFor],
  );
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function usePqc() {
  const c = useContext(Ctx);
  if (!c) throw new Error("usePqc outside PqcProvider");
  return c;
}
