# Umbra on QoreChain — frontend port

Contract: `0x4963D31CE653fF77D665dA373645688eFEB6d440` (testnet, EVM 9800). Config in `.env.example`.
`yarn install && yarn dev`

## Flow

1. **Setup tab** – load an ML-DSA-87 key (derived from a wallet signature, or imported), register it on-chain
   (PoP, via Keplr/Leap or mnemonic), open a scoped EVM window.
2. Deposit / Swap / Withdraw / Yield behave as before; every proof-based action is also ML-DSA-87 signed
   over the contract's own `*Digest` views.

## Assumptions to verify on testnet (PqAuth.sol was not provided)

- `pqSig` = ML-DSA-87 signature over the raw 32-byte digest returned by the digest views.
- Proof flavour `VITE_PROOF_FLAVOUR` must match the deployed Barretenberg verifier (default `plain` = keccak, matching `make gen-verifier`; `zk` = keccakZK).
- fBTC/FETH test tokens: Mint button tries `mint(address,uint256)` then `faucet()`.
