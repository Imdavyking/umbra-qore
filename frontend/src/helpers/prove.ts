import { poseidon2Hash } from "@zkpassport/poseidon2";
import type { Address, Hex } from "viem";
import { merkleTree } from "./merkle_tree";
import { fetchAllCommitments } from "../qore/chainLogs";
import { readUmbra, toBytes32 } from "../qore/clients";
import type { NoteData } from "./get_note";
import type { GeneratedProof } from "./gen_proof";

export interface PreparedProof {
  proof: Hex;
  root: Hex;
  nullifierHash: Hex;
}

/**
 * Rebuild the Merkle tree from on-chain Deposit events, prove membership of `note`,
 * and bind the proof to `recipient` (public input Poseidon2(recipient)).
 */
export async function proveNote(
  note: NoteData,
  recipient: Address,
  generateProof: (i: Record<string, any>, log?: (m: string) => void) => Promise<GeneratedProof>,
  onLog?: (m: string) => void,
): Promise<PreparedProof> {
  onLog?.("Reading deposits from chain…");
  const commitments = await fetchAllCommitments();
  const tree = await merkleTree(commitments);
  const leafIndex = tree.getIndex(BigInt(note.commitment).toString());
  if (leafIndex === -1) throw new Error("Commitment not found in on-chain deposit events.");

  const mp = tree.proof(leafIndex);
  const root = toBytes32(mp.root);
  if (!(await readUmbra<boolean>("isKnownRoot", [root])))
    throw new Error("Locally rebuilt Merkle root is unknown to the contract (hash/zero-value mismatch or a stale tree).");

  const nullifierHash = toBytes32(poseidon2Hash([BigInt(note.nullifier)]));
  const recipientHash = "0x" + poseidon2Hash([BigInt(recipient)]).toString(16);

  const out = await generateProof(
    {
      root: BigInt(mp.root).toString(),
      nullifier_hash: nullifierHash,
      recipient: BigInt(recipient).toString(),
      recipient_hash: recipientHash,
      nullifier: note.nullifier,
      secret: note.secret,
      merkle_proof: mp.pathElements.map((e: any) => e.toString()),
      is_even: mp.pathIndices.map((i: number) => i % 2 === 0),
    },
    onLog,
  );

  // sanity: public inputs must equal what the contract will recompute
  const [r, n] = out.publicInputs;
  if (BigInt(r) !== BigInt(root) || BigInt(n) !== BigInt(nullifierHash))
    throw new Error("Proof public inputs don't match the expected root / nullifier.");
  return { proof: out.proof, root, nullifierHash };
}
