import { formatUnits } from "viem";

export const shortenAddress = (addr?: string | null) =>
  !addr || addr.length < 10 ? (addr ?? "") : `${addr.slice(0, 6)}…${addr.slice(-4)}`;

export const fmtUnits = (v: bigint | undefined | null, decimals: number, maxFrac = 6) => {
  if (v == null) return "—";
  const n = Number(formatUnits(v, decimals));
  return n.toLocaleString(undefined, { maximumFractionDigits: maxFrac });
};

export const hexRoot = (val: unknown) => {
  try {
    return "0x" + BigInt(val as bigint | string).toString(16).slice(0, 12) + "…";
  } catch {
    return "—";
  }
};

export const randomFieldHex = (): `0x${string}` =>
  ("0x" +
    Array.from(crypto.getRandomValues(new Uint8Array(31)))
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("")) as `0x${string}`;

export const randomBytes32Hex = (): `0x${string}` =>
  ("0x" +
    Array.from(crypto.getRandomValues(new Uint8Array(32)))
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("")) as `0x${string}`;

export const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
