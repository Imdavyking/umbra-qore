/**
 * QoreSeal encryption-key (ML-KEM-1024) registry.
 * Publishes the same key Umbra already derives for note backups (from a wallet signature)
 * under the account, so others can look it up and seal to it. Hybrid-signed, because the
 * account has a registered PQC key. Registering again replaces the key.
 */
import {
  describeKemRegistryError,
  MSG_REGISTER_KEM_KEY_TYPE_URL,
  validateMlkemPublicKey,
} from "@qorechain/qoreseal";
import type { PqcKeypair } from "@qorechain/sdk";
import { toQorAddress } from "@qorechain/evm";
import type { Address, WalletClient } from "viem";
import { sealKeys } from "./encrypt";
import { connect, type NativeSigner } from "./native";

/** Find the ML-KEM public key on the derived seal keys. */
function mlkemPublicKeyOf(keys: unknown): Uint8Array {
  const k = keys as Record<string, unknown>;
  const nested = (name: string) =>
    (k[name] as Record<string, unknown> | undefined) ?? {};
  const candidates = [
    k.mlkemPublicKey,
    nested("mlkem").publicKey,
    nested("mlkem").pk,
    k.mlkemPk,
    nested("publicKeys").mlkem,
  ];
  const pk = candidates.find((c): c is Uint8Array => c instanceof Uint8Array);
  if (!pk) {
    throw new Error(
      `Could not find the ML-KEM public key on the seal keys (fields: ${Object.keys(k).join(", ")}). ` +
        `Check the SealKeyPair type in @qorechain/qoreseal and adjust mlkemPublicKeyOf().`,
    );
  }
  // Returns void and throws INVALID_KEY on failure (it is not a boolean check).
  validateMlkemPublicKey(pk);
  return pk;
}

export interface RegisterKemResult {
  transactionHash: string;
  code: number;
}

export async function registerKemKey(
  signer: NativeSigner,
  evmAddress: Address,
  pqcKeypair: PqcKeypair,
  wallet: WalletClient,
): Promise<RegisterKemResult> {
  const sender = toQorAddress(evmAddress);

  // Same derivation as note backups: one wallet signature -> deterministic seal keys.
  const keys = await sealKeys(wallet, evmAddress);
  const publicKey = mlkemPublicKeyOf(keys);
  // buildRegisterKemKeyMessage() returns an already protobuf-encoded Any ({ typeUrl, value: bytes }).
  // The SDK's tx client encodes messages itself from { typeUrl, value: <object> }, so feeding it
  // pre-encoded bytes made it read an empty `sender` ("empty address string is not allowed").
  // Pass the plain message object instead (MsgRegisterKEMKey { sender, algorithm_id: 2, public_key }).
  const msg = {
    typeUrl: MSG_REGISTER_KEM_KEY_TYPE_URL,
    value: {
      sender,
      algorithmId: 2,
      publicKey,
      // snake_case twins in case the registry's type reads the raw proto names
      algorithm_id: 2,
      public_key: publicKey,
    },
  };

  const { tx } = await connect(signer, evmAddress, pqcKeypair); // hybrid-signed
  try {
    const res = await tx.signAndBroadcast(
      [msg as never],
      { amount: [{ denom: "uqor", amount: "40000" }], gas: "400000" },
      "umbra: register qoreseal encryption key",
    );
    if (res.code !== 0) {
      throw new Error(
        describeKemRegistryError("pqc", res.code) ??
          `Registration failed (code ${res.code}), tx ${res.transactionHash}`,
      );
    }

    return { transactionHash: res.transactionHash, code: res.code };
  } finally {
    tx.disconnect();
  }
}
