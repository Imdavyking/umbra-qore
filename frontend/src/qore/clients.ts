import { createPublicClient, http, type PublicClient, type Address, type Hex } from "viem";
import { CHAIN, CONTRACT_ADDRESS, NETWORK } from "./config";
import { UMBRA_ABI, ERC20_ABI } from "./abi";

export const publicClient: PublicClient = createPublicClient({
  chain: CHAIN,
  transport: http(NETWORK.endpoints.evmRpc),
});

export const readUmbra = <T = unknown>(functionName: string, args: readonly unknown[] = []) =>
  publicClient.readContract({
    address: CONTRACT_ADDRESS,
    abi: UMBRA_ABI,
    functionName: functionName as never,
    args: args as never,
  }) as Promise<T>;

export interface TokenInfo {
  address: Address;
  decimals: number;
  symbol: string;
}

let tokensPromise: Promise<{ fbtc: TokenInfo; feth: TokenInfo; fusd: TokenInfo }> | null = null;

/** Token addresses are read from the deployed contract, never hard-coded. */
export function loadTokens() {
  tokensPromise ??= (async () => {
    const [fbtc, feth, fusd] = await Promise.all([
      readUmbra<Address>("fbtc"),
      readUmbra<Address>("FETH"),
      readUmbra<Address>("fusd"),
    ]);
    const info = async (address: Address, fallback: string, dec: number): Promise<TokenInfo> => {
      const [decimals, symbol] = await Promise.all([
        publicClient.readContract({ address, abi: ERC20_ABI, functionName: "decimals" }).catch(() => dec),
        publicClient.readContract({ address, abi: ERC20_ABI, functionName: "symbol" }).catch(() => fallback),
      ]);
      return { address, decimals: Number(decimals), symbol: String(symbol) };
    };
    return {
      fbtc: await info(fbtc, "fBTC", 8),
      feth: await info(feth, "fETH", 18),
      fusd: await info(fusd, "fUSD", 6),
    };
  })().catch((e) => {
    tokensPromise = null;
    throw e;
  });
  return tokensPromise;
}

export const erc20Balance = (token: Address, holder: Address) =>
  publicClient.readContract({ address: token, abi: ERC20_ABI, functionName: "balanceOf", args: [holder] });

export const erc20Allowance = (token: Address, owner: Address, spender: Address) =>
  publicClient.readContract({ address: token, abi: ERC20_ABI, functionName: "allowance", args: [owner, spender] });

export const toBytes32 = (v: bigint | string): Hex =>
  `0x${BigInt(v).toString(16).padStart(64, "0")}` as Hex;
