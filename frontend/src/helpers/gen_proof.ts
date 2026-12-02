import { useEffect, useRef } from "react";
import { Noir, type CompiledCircuit } from "@noir-lang/noir_js";
import { UltraHonkBackend } from "@aztec/bb.js";
import initNoirC from "@noir-lang/noirc_abi";
import initACVM from "@noir-lang/acvm_js";
import acvm from "@noir-lang/acvm_js/web/acvm_js_bg.wasm?url";
import noirc from "@noir-lang/noirc_abi/web/noirc_abi_wasm_bg.wasm?url";
import { bytesToHex, type Hex } from "viem";
import circuit from "../assets/circuit.json";
import { PROOF_FLAVOUR } from "../qore/config";

export interface GeneratedProof {
  /** Raw UltraHonk proof, ready for the Solidity verifier's `bytes proof`. */
  proof: Hex;
  /** Public inputs as 32-byte hex words: [root, nullifierHash, Poseidon2(recipient)]. */
  publicInputs: Hex[];
}

let wasmReady: Promise<unknown> | null = null;
const initWasm = () =>
  (wasmReady ??= Promise.all([initACVM(fetch(acvm)), initNoirC(fetch(noirc))]));

/**
 * Generates the membership proof in-browser (Noir + Barretenberg UltraHonk).
 * Output is the *Solidity* verifier ABI: (proof, publicInputs) — no Garaga calldata.
 */
export function useZkVerifier() {
  const busy = useRef(false);
  useEffect(() => { void initWasm(); }, []);

  const generateProof = async (
    input: Record<string, any>,
    onLog?: (msg: string) => void,
  ): Promise<GeneratedProof> => {
    if (busy.current) throw new Error("A proof is already being generated.");
    busy.current = true;
    try {
      await initWasm();
      const noir = new Noir(circuit as CompiledCircuit);
      onLog?.("🧮 Generating witness...");
      const { witness } = await noir.execute(input);

      onLog?.("🔒 Generating proof...");
      const honk = new UltraHonkBackend((circuit as { bytecode: any }).bytecode, {
        threads: 1,
        logger: (m) => onLog?.(`[Honk] ${m}`),
      });
      try {
        const p = await honk.generateProof(
          witness,
          PROOF_FLAVOUR === "zk" ? { keccakZK: true } : { keccak: true },
        );
        const publicInputs = p.publicInputs.map(
          (x: string) => ("0x" + BigInt(x).toString(16).padStart(64, "0")) as Hex,
        );
        return { proof: bytesToHex(p.proof), publicInputs };
      } finally {
        await honk.destroy();
      }
    } finally {
      busy.current = false;
    }
  };

  return { generateProof };
}
