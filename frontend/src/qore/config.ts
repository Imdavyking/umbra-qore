/// <reference types="vite/client" />
import {
  getNetwork,
  type NetworkConfig,
  type NetworkName,
} from "@qorechain/sdk";
import { qorechain, qorechainTestnet } from "@qorechain/evm";
import { defineChain, type Address, type Chain } from "viem";

const env = import.meta.env;

export const NETWORK_NAME: NetworkName =
  env.VITE_QORE_NETWORK === "mainnet" ? "mainnet" : "testnet";

const preset = getNetwork(NETWORK_NAME);
const baseChain = NETWORK_NAME === "mainnet" ? qorechain : qorechainTestnet;

/** SDK network preset with any VITE_* endpoint overrides merged in. */
export const NETWORK: NetworkConfig = {
  ...preset,
  explorerUrl:
    env.VITE_EXPLORER ||
    baseChain.blockExplorers?.default.url ||
    preset.explorerUrl,
  endpoints: {
    ...preset.endpoints,
    evmRpc: env.VITE_EVM_RPC || preset.endpoints.evmRpc,
    rest: env.VITE_REST || preset.endpoints.rest,
    rpc: env.VITE_COSMOS_RPC || preset.endpoints.rpc,
  },
};

export const CHAIN: Chain = defineChain({
  ...baseChain,
  rpcUrls: { default: { http: [NETWORK.endpoints.evmRpc] } },
} as Chain);

export const EVM_CHAIN_ID = CHAIN.id;
export const COSMOS_CHAIN_ID = NETWORK.chainId;

export const CONTRACT_ADDRESS = (env.VITE_CONTRACT_ADDRESS ||
  "0x4963D31CE653fF77D665dA373645688eFEB6d440") as Address;
export const BACKEND_URL: string = env.VITE_BACKEND_URL ?? "";
export const DEPLOY_BLOCK = BigInt(env.VITE_DEPLOY_BLOCK || "0");
export const PROOF_FLAVOUR: "zk" | "plain" =
  env.VITE_PROOF_FLAVOUR === "plain" ? "plain" : "zk";

export const FIELD_MODULUS = BigInt(
  "21888242871839275222246405745257275088548364400416034343698204186575808495617",
);

// Token precisions (from the contract)
export const FBTC_DECIMALS = 8;
export const FETH_DECIMALS = 18;
export const FUSD_DECIMALS = 6;
export const BTC_DENOMINATION = 1_000n; // 1,000 sat of fBTC per note

export const explorerTx = (hash: string) =>
  NETWORK.explorerUrl ? `${NETWORK.explorerUrl}/tx/${hash}` : undefined;
