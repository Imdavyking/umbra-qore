/**
 * Note backup encryption with QoreSeal (ML-KEM-1024 + X25519 hybrid envelope) to *yourself*.
 * The seal keys are derived deterministically from a wallet signature, so the same wallet can
 * always re-open the envelope — no extra secret to store.
 */
import { envelopeFromText, envelopeToText, open, recipientOf, seal, sealKeysFromSeed } from "@qorechain/qoreseal";
import { shake256 } from "@qorechain/pqc";
import { hexToBytes, type Address, type WalletClient } from "viem";
import { COSMOS_CHAIN_ID } from "./config";

const PURPOSE = "umbra-note-backup";
const MESSAGE = (a: string) =>
  `Umbra · derive my note-backup encryption key\n\nAccount: ${a}\nPurpose: ${PURPOSE}\n\nOnly sign this on the Umbra app.`;

export interface Note { nullifier: string; secret: string; commitment: string }

export async function sealKeys(wallet: WalletClient, address: Address) {
  const sig = await wallet.signMessage({ account: address, message: MESSAGE(address) });
  const seed = shake256(new Uint8Array([...new TextEncoder().encode("umbra:seal:v1|"), ...hexToBytes(sig)]), 32);
  return sealKeysFromSeed(seed);
}

export async function encryptNote(wallet: WalletClient, address: Address, note: Note): Promise<string> {
  const keys = await sealKeys(wallet, address);
  const env = seal({
    chainId: COSMOS_CHAIN_ID,
    purpose: PURPOSE,
    recipients: [recipientOf(keys)],
    plaintext: new TextEncoder().encode(JSON.stringify(note)),
  });
  return envelopeToText(env);
}

export async function decryptNote(wallet: WalletClient, address: Address, encrypted: string): Promise<Note> {
  const keys = await sealKeys(wallet, address);
  const pt = open({ chainId: COSMOS_CHAIN_ID, purpose: PURPOSE, envelope: envelopeFromText(encrypted), keys });
  return JSON.parse(new TextDecoder().decode(pt));
}
