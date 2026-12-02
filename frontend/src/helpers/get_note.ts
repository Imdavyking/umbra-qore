import type { Address, WalletClient } from "viem";
import { decryptNote } from "../qore/encrypt";

const GATEWAY = import.meta.env.VITE_STORACHA_GATEWAY ?? "https://storacha.link";

export interface NoteData {
  nullifier: string;
  secret: string;
  commitment: string;
}

export async function getNoteFromCid(wallet: WalletClient, address: Address, cid: string): Promise<NoteData> {
  const res = await fetch(`${GATEWAY}/ipfs/${cid.trim()}`);
  if (!res.ok) throw new Error(`IPFS gateway error: ${res.status}`);
  const json = await res.json();
  if (!json.encrypted) throw new Error("Invalid IPFS payload — missing encrypted field");
  return decryptNote(wallet, address, json.encrypted);
}
