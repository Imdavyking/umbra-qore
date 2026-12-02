import type {
  Abi,
  Address,
  Hash,
  TransactionReceipt,
  WalletClient,
} from "viem";
import { ai } from "@qorechain/evm";
import { publicClient } from "./clients";
import { UMBRA_ABI } from "./abi";
import { CONTRACT_ADDRESS } from "./config";
import { toast } from "react-toastify";

interface SendArgs {
  walletClient: WalletClient;
  address?: Address;
  abi?: Abi;
  functionName: string;
  args?: readonly unknown[];
  /** Skip the QoreChain AI risk pre-flight (it's advisory only). */
  skipPreflight?: boolean;
}

const sameAddr = (a?: string, b?: string) =>
  !!a && !!b && a.toLowerCase() === b.toLowerCase();
const is4100 = (e: any) =>
  e?.code === 4100 ||
  e?.cause?.code === 4100 ||
  /not been authorized|unauthorized/i.test(String(e?.message ?? e));

/** Make sure the wallet currently authorises THIS site for `from` (EIP-1193 4100 otherwise). */
async function ensureAuthorized(walletClient: WalletClient, from: Address) {
  const req = walletClient.request as (a: {
    method: string;
    params?: unknown[];
  }) => Promise<any>;
  let accts: string[] = await req({ method: "eth_accounts" }).catch(() => []);
  if (!accts.some((a) => sameAddr(a, from))) {
    accts = await req({ method: "eth_requestAccounts" }); // pops the wallet's connect/permission prompt
  }
  if (!accts.some((a) => sameAddr(a, from)))
    throw new Error(
      `Your wallet has not authorised ${from} for this site (it exposes ${accts[0] ?? "no account"}). ` +
        `In the wallet, open connected sites / permissions, allow ${from}, select it as the active account, then retry.`,
    );
}

/** simulate → (advisory AI risk check) → send → wait. Throws on revert. */
export async function sendTx({
  walletClient,
  address = CONTRACT_ADDRESS,
  abi = UMBRA_ABI as unknown as Abi,
  functionName,
  args = [],
  skipPreflight,
}: SendArgs): Promise<{ hash: Hash; receipt: TransactionReceipt }> {
  const account = walletClient.account!;
  const base = { account, address, abi, functionName, args } as any;

  // 1. simulate: surfaces custom errors before the wallet pops up
  const { request } = await publicClient.simulateContract(base);

  // 2. explicit gas with headroom (honk verification + PQC precompile are gas-heavy)
  const est = await publicClient.estimateContractGas(base);
  const gas = (est * 12n) / 10n;

  // 3. advisory on-chain AI risk score (QoreChain precompile; ignored if unavailable)
  if (!skipPreflight) {
    try {
      const data = (await import("viem")).encodeFunctionData({
        abi,
        functionName,
        args,
      } as any);
      const pf = await Promise.race([
        ai.simulateWithRiskScore(publicClient, {
          from: account.address,
          to: address,
          data,
        }),
        new Promise<never>((_, rej) =>
          setTimeout(() => rej(new Error("timeout")), 2500),
        ),
      ]);
      if (!pf.safe)
        toast.warning(
          `QoreChain AI pre-flight flagged this tx (risk level ${pf.risk.level}).`,
        );
    } catch {
      /* precompile inactive or slow: carry on */
    }
  }

  await ensureAuthorized(walletClient, account.address);
  let hash: Hash;
  try {
    hash = await walletClient.writeContract({ ...(request as any), gas });
  } catch (e) {
    if (!is4100(e)) throw e;
    // permission lapsed (locked wallet / revoked / session resumed silently): re-request once and retry
    await (walletClient.request as any)({ method: "eth_requestAccounts" });
    await ensureAuthorized(walletClient, account.address);
    hash = await walletClient.writeContract({ ...(request as any), gas });
  }
  const receipt = await publicClient.waitForTransactionReceipt({
    hash,
    timeout: 180_000,
  });
  if (receipt.status !== "success")
    throw new Error("Transaction reverted on-chain.");
  return { hash, receipt };
}
