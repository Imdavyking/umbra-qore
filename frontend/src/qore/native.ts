/**
 * Native (Cosmos) lane operations the EVM wallet can't do by itself:
 *  - registering the ML-DSA-87 key (MsgRegisterPQCKeyV2 + proof of possession)
 *  - opening / closing the (scoped) EVM authorisation window — hybrid signed
 * Signer is either Keplr/Leap (injected) or a mnemonic held in memory for this call only.
 */
import {
  closeEvmWindowMsg,
  createClient,
  deriveUnifiedAccount,
  EthNativeSigner,
  ensurePqcRegistered,
  getCosmosWallet,
  openEvmWindowMsg,
  type PqcKeypair,
  type TxClient,
} from "@qorechain/sdk";
import {
  evmWindowStatus,
  evmWindowCost,
  toQorAddress,
  type EvmWindow,
} from "@qorechain/evm";
import { hexToBytes, type Address } from "viem";
import { publicClient } from "./clients";
import { CONTRACT_ADDRESS, NETWORK, NETWORK_NAME } from "./config";
import { loadTokens } from "./clients";

export type NativeSigner =
  | { kind: "keplr"; wallet: "keplr" | "leap" }
  | { kind: "mnemonic"; mnemonic: string };

const client = () =>
  createClient({
    network: NETWORK_NAME,
    endpoints: NETWORK.endpoints,
    chainId: NETWORK.chainId,
  });

export const getWindow = (address: Address): Promise<EvmWindow> =>
  evmWindowStatus({ rest: NETWORK.endpoints.rest, address });

/** Minimal TxClient-shaped handle (what ensurePqcRegistered / openWindow / closeWindow use). */
interface NativeTx {
  senderAddress: string;
  signAndBroadcast(
    messages: readonly { typeUrl: string; value: unknown }[],
    fee: { amount: { denom: string; amount: string }[]; gas: string },
    memo?: string,
  ): Promise<{ transactionHash: string; code: number }>;
  disconnect(): void;
}

const REST = () => NETWORK.endpoints.rest.replace(/\/+$/, "");

/** Account number + sequence over REST (works for base_account / eth_account shapes). */
async function fetchAccountInfo(
  address: string,
): Promise<{ accountNumber: bigint; sequence: bigint }> {
  const r = await fetch(`${REST()}/cosmos/auth/v1beta1/accounts/${address}`);
  if (r.status === 404 || r.status === 400 || r.status === 500) {
    throw new Error(
      `Account ${address} does not exist on chain. Send some QOR to it before signing.`,
    );
  }
  if (!r.ok) throw new Error(`account lookup failed: HTTP ${r.status}`);
  const j = await r.json();
  const a = j.account?.base_account ?? j.account;
  return {
    accountNumber: BigInt(a.account_number ?? 0),
    sequence: BigInt(a.sequence ?? 0),
  };
}

/** Broadcast raw tx bytes over REST (sync) and wait until it lands in a block. */
const restBroadcaster = {
  async broadcastTx(tx: Uint8Array, timeoutMs = 60_000, pollMs = 1_500) {
    let bin = "";
    tx.forEach((b) => (bin += String.fromCharCode(b)));
    const res = await fetch(`${REST()}/cosmos/tx/v1beta1/txs`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        tx_bytes: btoa(bin),
        mode: "BROADCAST_MODE_SYNC",
      }),
    });
    const j = await res.json();
    const r = j.tx_response;
    if (!r)
      throw new Error(j.message ?? `broadcast failed: HTTP ${res.status}`);
    if (r.code !== 0)
      return {
        code: r.code,
        transactionHash: r.txhash,
        rawLog: r.raw_log,
        codespace: r.codespace,
      };
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      await new Promise((ok) => setTimeout(ok, pollMs));
      const t = await fetch(`${REST()}/cosmos/tx/v1beta1/txs/${r.txhash}`);
      if (!t.ok) continue;
      const tr = (await t.json()).tx_response;
      if (tr)
        return {
          code: tr.code,
          transactionHash: tr.txhash,
          height: Number(tr.height),
          gasUsed: BigInt(tr.gas_used ?? 0),
          gasWanted: BigInt(tr.gas_wanted ?? 0),
          rawLog: tr.raw_log,
          codespace: tr.codespace,
        };
    }
    throw new Error(`tx ${r.txhash} not confirmed within ${timeoutMs / 1000}s`);
  },
};

/**
 * Mnemonic path. The account is the *unified eth-native* one: m/44'/60'/0'/0/0, address =
 * keccak20(pubkey) rendered as qor1… (== toQorAddress(evm)), pubkey type ethsecp256k1,
 * signature over keccak256(SignDoc). cosmjs' DirectSecp256k1Wallet would instead derive
 * ripemd160(sha256(pubkey)) — a DIFFERENT, unfunded qor1… address (the "does not exist" bug).
 */
function ethNativeTx(
  acct: Awaited<ReturnType<typeof deriveUnifiedAccount>>,
  pqcKeypair?: PqcKeypair,
): NativeTx {
  const signer = new EthNativeSigner(
    { ...acct, ...(pqcKeypair ? { pqc: pqcKeypair } : {}) } as never,
    {
      signMode: pqcKeypair ? "hybrid" : "classical",
      rest: NETWORK.endpoints.rest,
    },
  );
  return {
    senderAddress: signer.address,
    async signAndBroadcast(messages, fee, memo = "") {
      const { accountNumber, sequence } = await fetchAccountInfo(
        signer.address,
      );
      const res = await signer.signAndBroadcast(restBroadcaster as never, {
        chainId: NETWORK.chainId,
        accountNumber,
        sequence,
        messages: messages as never,
        fee,
        memo,
      });
      return { transactionHash: res.transactionHash, code: res.code };
    },
    disconnect() {},
  };
}

export async function connect(
  signer: NativeSigner,
  evmAddress: Address,
  pqcKeypair?: PqcKeypair,
) {
  const c = client();
  if (signer.kind === "mnemonic") {
    const acct = await deriveUnifiedAccount(signer.mnemonic.trim());
    if (acct.evm.toLowerCase() !== evmAddress.toLowerCase())
      throw new Error(
        `That mnemonic derives ${acct.evm}, not your connected wallet ${evmAddress}.`,
      );
    if (acct.cosmos !== toQorAddress(evmAddress))
      throw new Error(
        `Derived ${acct.cosmos}, expected ${toQorAddress(evmAddress)}.`,
      );
    const tx = ethNativeTx(acct, pqcKeypair) as unknown as TxClient;
    return {
      tx,
      ecdsaPubkey: hexToBytes(acct.publicKey as `0x${string}`),
      acctPqc: acct.pqc,
    };
  }
  const w = await getCosmosWallet({ wallet: signer.wallet, network: NETWORK });
  const me =
    w.accounts.find((a) => a.address === toQorAddress(evmAddress)) ??
    w.accounts[0];
  if (me.address !== toQorAddress(evmAddress))
    throw new Error(
      `${signer.wallet} is on ${me.address}, expected ${toQorAddress(evmAddress)} (same key as your EVM wallet).`,
    );
  const tx = await c.connectTx(
    w.signer as never,
    pqcKeypair ? { pqcKeypair } : undefined,
  );
  return { tx, ecdsaPubkey: me.pubkey, acctPqc: undefined };
}

/** Register `pqcKeypair` for the account (idempotent; refuses to overwrite a different key). */
export async function registerPqcKey(
  signer: NativeSigner,
  evmAddress: Address,
  pqcKeypair: PqcKeypair,
) {
  // Bootstrap registration is the one tx exempt from the hybrid requirement → classical signer.
  const { tx, ecdsaPubkey } = await connect(signer, evmAddress);
  try {
    return await ensurePqcRegistered(tx as TxClient, {
      pqcKeypair,
      ecdsaPubkey,
      rest: NETWORK.endpoints.rest,
      chainId: NETWORK.chainId,
      fee: { amount: [{ denom: "uqor", amount: "60000" }], gas: "600000" },
    });
  } finally {
    tx.disconnect();
  }
}

export interface OpenWindowOpts {
  blocks: number;
  maxTxs: number;
  gasPerTx: bigint;
  /** restrict recipients to Umbra + its three tokens */
  scoped: boolean;
}

/** Budget (uqor) a window needs so `maxTxs` Umbra-sized transactions fit. */
export async function windowBudgetUqor(
  o: Pick<OpenWindowOpts, "maxTxs" | "gasPerTx">,
) {
  const gasPrice = await publicClient.getGasPrice();
  return (
    evmWindowCost({ gas: o.gasPerTx, maxFeePerGas: (gasPrice * 15n) / 10n }) *
    BigInt(o.maxTxs)
  ).toString();
}

export async function openWindow(
  signer: NativeSigner,
  evmAddress: Address,
  pqcKeypair: PqcKeypair,
  o: OpenWindowOpts,
) {
  const { tx } = await connect(signer, evmAddress, pqcKeypair); // hybrid-signed
  try {
    const targets = o.scoped
      ? (() =>
          loadTokens().then((t) => [
            CONTRACT_ADDRESS,
            t.fbtc.address,
            t.feth.address,
            t.fusd.address,
          ]))()
      : Promise.resolve(undefined);
    const allowedTargets = await targets;
    const msg = openEvmWindowMsg({
      sender: toQorAddress(evmAddress),
      blocks: o.blocks,
      maxTxs: o.maxTxs,
      maxValue: await windowBudgetUqor(o),
      ...(allowedTargets ? { allowedTargets } : {}),
    } as never);
    return await tx.signAndBroadcast(
      [msg],
      { amount: [{ denom: "uqor", amount: "40000" }], gas: "400000" },
      "umbra: open evm window",
    );
  } finally {
    tx.disconnect();
  }
}

export async function closeWindow(
  signer: NativeSigner,
  evmAddress: Address,
  pqcKeypair: PqcKeypair,
) {
  const { tx } = await connect(signer, evmAddress, pqcKeypair);
  try {
    return await tx.signAndBroadcast(
      [closeEvmWindowMsg(toQorAddress(evmAddress))],
      { amount: [{ denom: "uqor", amount: "40000" }], gas: "400000" },
      "umbra: close evm window",
    );
  } finally {
    tx.disconnect();
  }
}
