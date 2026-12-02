import { parseAbiItem, type Address, type Log } from "viem";
import { publicClient, readUmbra } from "./clients";
import { CONTRACT_ADDRESS, DEPLOY_BLOCK } from "./config";
import { UMBRA_ABI } from "./abi";

const EV = {
  deposit: parseAbiItem("event Deposit(bytes32 indexed commitment, uint32 leafIndex, uint64 timestamp)"),
  posted: parseAbiItem("event FbtcOrderPosted(bytes32 indexed orderId, address fbtcSeller, address aliceFETHDestination, uint256 fbtcAmount, uint256 quotedFETHAmount, bytes32 hashlock, uint64 expiry, uint64 rateExpiry)"),
  filled: parseAbiItem("event FbtcOrderFilled(bytes32 indexed fbtcOrderId, bytes32 indexed FETHOrderId, address bob, uint256 FETHAmountLocked, uint64 bobExpiry)"),
};

/** getLogs over [from, to] in adaptive chunks (public RPCs cap the block range). */
async function scan<T extends Log>(event: any, from: bigint, to: bigint): Promise<T[]> {
  const out: T[] = [];
  let span = 100_000n;
  let cursor = from;
  while (cursor <= to) {
    const end = cursor + span - 1n > to ? to : cursor + span - 1n;
    try {
      const logs = await publicClient.getLogs({ address: CONTRACT_ADDRESS, event, fromBlock: cursor, toBlock: end });
      out.push(...(logs as unknown as T[]));
      cursor = end + 1n;
    } catch (e) {
      if (span <= 500n) throw e;
      span /= 4n;
    }
  }
  return out;
}

// ── deposits (cached per contract in localStorage, resumes from last scanned block) ──
const CACHE_KEY = `umbra:deposits:${CONTRACT_ADDRESS.toLowerCase()}`;
interface DepositCache { lastBlock: string; leaves: Record<string, string> } // leafIndex -> commitment

function loadCache(): DepositCache {
  try {
    const c = JSON.parse(localStorage.getItem(CACHE_KEY) ?? "");
    if (c?.leaves) return c;
  } catch { /* none */ }
  return { lastBlock: (DEPLOY_BLOCK > 0n ? DEPLOY_BLOCK - 1n : -1n).toString(), leaves: {} };
}

/** All deposit commitments ordered by leaf index. Verified against the contract's leaf count. */
export async function fetchAllCommitments(): Promise<string[]> {
  const cache = loadCache();
  const head = await publicClient.getBlockNumber();
  const from = BigInt(cache.lastBlock) + 1n;
  if (from <= head) {
    const logs = await scan<any>(EV.deposit, from < 0n ? 0n : from, head);
    for (const l of logs) cache.leaves[String(l.args.leafIndex)] = BigInt(l.args.commitment).toString();
    cache.lastBlock = head.toString();
    try { localStorage.setItem(CACHE_KEY, JSON.stringify(cache)); } catch { /* quota */ }
  }
  const expected = Number(await readUmbra<number>("nextLeafIndex"));
  const out: string[] = [];
  for (let i = 0; i < expected; i++) {
    const c = cache.leaves[String(i)];
    if (c === undefined) {
      localStorage.removeItem(CACHE_KEY);
      throw new Error(`Missing deposit event for leaf ${i}. The RPC may prune old logs — set VITE_DEPLOY_BLOCK.`);
    }
    out.push(c);
  }
  return out;
}

// ── orders ────────────────────────────────────────────────────────────────────
export interface FbtcOrderView {
  orderId: `0x${string}`;
  fbtcSeller: Address;
  fbtcBuyer: Address;
  aliceFETHDestination: Address;
  hashlock: `0x${string}`;
  fbtcAmount: bigint;
  quotedFETHAmount: bigint;
  expiry: number;
  rateExpiry: number;
  isFilled: boolean;
  isWithdrawn: boolean;
  isRefunded: boolean;
  swapInitiated: boolean;
  secret: `0x${string}`;
}
export interface FETHOrderView {
  orderId: `0x${string}`;
  FETHSeller: Address;
  FETHBuyer: Address;
  hashlock: `0x${string}`;
  FETHAmount: bigint;
  expiry: number;
  isWithdrawn: boolean;
  isRefunded: boolean;
  fbtcOrderId: `0x${string}`;
}

export async function getFbtcOrder(orderId: `0x${string}`): Promise<FbtcOrderView> {
  const o: any = await publicClient.readContract({
    address: CONTRACT_ADDRESS, abi: UMBRA_ABI, functionName: "getFbtcOrder", args: [orderId],
  });
  return { ...o, orderId, expiry: Number(o.expiry), rateExpiry: Number(o.rateExpiry) };
}
export async function getFETHOrder(orderId: `0x${string}`): Promise<FETHOrderView> {
  const o: any = await publicClient.readContract({
    address: CONTRACT_ADDRESS, abi: UMBRA_ABI, functionName: "getFETHOrder", args: [orderId],
  });
  return { ...o, orderId, expiry: Number(o.expiry) };
}

/** Every order ever posted/filled, with current on-chain state. */
export async function fetchAllOrders(): Promise<{ fbtc: FbtcOrderView[]; feth: FETHOrderView[] }> {
  const head = await publicClient.getBlockNumber();
  const start = DEPLOY_BLOCK;
  const [posted, filled] = await Promise.all([
    scan<any>(EV.posted, start, head),
    scan<any>(EV.filled, start, head),
  ]);
  const fbtc = await Promise.all(posted.map((l) => getFbtcOrder(l.args.orderId)));
  const feth = await Promise.all(filled.map((l) => getFETHOrder(l.args.FETHOrderId)));
  return { fbtc, feth };
}
