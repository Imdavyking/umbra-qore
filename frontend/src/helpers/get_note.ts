import type { Address, WalletClient } from "viem";
import { decryptNote } from "../qore/encrypt";

const PINATA_GATEWAY =
  import.meta.env.VITE_PINATA_GATEWAY ?? "https://gateway.pinata.cloud";

export interface NoteData {
  nullifier: string;
  secret: string;
  commitment: string;
}

// bafkreieuuhnvx7fautt4p4pumxkp7t5yonrlpp4u73armc2uoofkngmiym.ipfs.inbrowser.link/

export async function getNoteFromCid(
  wallet: WalletClient,
  address: Address,
  cid: string,
): Promise<NoteData> {
  const res = await fetch(`${PINATA_GATEWAY}/ipfs/${cid.trim()}`);
  if (!res.ok) throw new Error(`IPFS gateway error: ${res.status}`);
  const json = await res.json();
  if (!json.encrypted)
    throw new Error("Invalid IPFS payload — missing encrypted field");
  return decryptNote(wallet, address, json.encrypted);
}
