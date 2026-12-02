# Umbra on QoreChain
Private, fixed-denomination fBTC pool on QoreChain with zero-knowledge membership proofs, post-quantum (ML-DSA-87) authorization, optional ERC-4626 yield, and an fBTC ⇄ fETH hash-time-locked swap.

> ⚠️ **Unaudited. Testnet / hackathon use only.** Do not use real funds or mainnet keys.

Umbra is a Solidity port of [Imdavyking/umbra_swap](https://github.com/Imdavyking/umbra_swap) (Cairo / Starknet), extended with a QoreChain post-quantum layer.

## How it works

| Flow            | What happens                                                                                                                                                                                                 |
| --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Deposit**     | Locks 1,000 sat of fBTC and inserts `commitment = Poseidon2(nullifier, secret)` into a depth-10 Poseidon2 Merkle tree.                                                                                       |
| **ZK withdraw** | Submits an UltraHonk (Noir / Barretenberg) proof of membership. Public inputs: `root`, `nullifierHash`, `Poseidon2(recipient)`. The recipient is bound to the proof, so a mempool copy can't redirect funds. |
| **Yield**       | `startEarning` consumes a note and parks the fBTC in an ERC-4626 vault; `stopEarning` returns principal + yield to the locked-in recipient.                                                                  |
| **Swap (HTLC)** | `postFbtcOrder` → `fillFbtcOrder` → `withdrawFETH` → `withdrawFbtc` swaps fBTC for fETH at an oracle-quoted rate. Refunds via `refundFbtc` / `refundFETH` after expiry.                                      |

### Post-quantum layer

QoreChain's `pqcVerify` precompile is used to require an **ML-DSA-87** signature from the relevant account on:

- `zkWithdrawFbtc`, `startEarning`, `stopEarning`
- `postFbtcOrder` (signed over every order parameter, which stops mempool order hijacking)
- every admin function (owner signature with a one-shot nonce, on top of `onlyOwner`)

The signed digests come from the contract's own `*Digest` views. The UltraHonk/BN254 membership proof itself is **not** post-quantum; the PQC layer protects _who is authorised_.

## Testnet deployment

| Item                        | Value                                        |
| --------------------------- | -------------------------------------------- |
| Cosmos chain ID             | `qorechain-diana`                            |
| EVM chain ID                | `9800`                                       |
| PrivateSwap                 | `0x4963D31CE653fF77D665dA373645688eFEB6d440` |
| UltraHonk verifier          | `0x895849a82bc4291e2049208B87e08beA2b01D1b6` |
| fBTC (8 decimals)           | `0x4604e7E45b2ecdbfbDc157103f5B2b62cb16451A` |
| fETH (18 decimals)          | `0x02292293c13880a26242690eb70a0e42B8E91c28` |
| fUSD (6 decimals)           | `0x97143B771D34ddb9130b807b135Ae675A5a963CA` |
| PQC Verify precompile       | `0x0000000000000000000000000000000000000a01` |
| PQC key registry precompile | `0x0000000000000000000000000000000000000a02` |

Mainnet is `qorechain-vladi` (EVM `9801`); set `VITE_QORE_NETWORK=mainnet` to target it.

## Repository layout

```
circuit/     Noir membership circuit (Poseidon2 commitment, nullifier, recipient binding, depth-10 Merkle path)
contract/    Foundry project: PrivateSwap, PqAuth, Poseidon2, incremental Merkle tree, generated HonkVerifier, tests, deploy script
frontend/    React + Vite + viem app (Setup / Deposit / Swap / Withdraw / Yield tabs)
indexer/     Exported contract ABI (src/abis)
Makefile     Toolchain install, circuit build/prove, verifier generation, contract and frontend tasks
note.sh      Developer scratch notes (PQC cosign, ERC-20 conversion, wallet testnet mode)
tx1.json, tx2.json, tx3.json   Sample unsigned MsgConvertCoin transactions (from --generate-only)
w.json                         Sample unsigned MsgOpenEVMWindow transaction
```

## Prerequisites

- [Foundry](https://book.getfoundry.sh/) (`forge`)
- [Noir](https://noir-lang.org/) `1.0.0-beta.16` and Barretenberg (`bb`) matching that version
- Node.js 22+ and `yarn`
- `jq`, `make`
- `qorechaind` CLI (only for the native-lane steps below)

The Makefile can install the Noir and Barretenberg toolchains:

```bash
make install-noir
make install-barretenberg
make install-bun
```

## Quick start (frontend)

```bash
make run-frontend        # yarn install, create frontend/.env, start Vite
# or, manually
cd frontend
cp .env.example .env
yarn install
yarn dev
```

### Frontend environment

| Variable                                                        | Purpose                                                                                                                                                                                            |
| --------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `VITE_CONTRACT_ADDRESS`                                         | Deployed PrivateSwap address.                                                                                                                                                                      |
| `VITE_QORE_NETWORK`                                             | `testnet` (`qorechain-diana`, EVM 9800) or `mainnet` (`qorechain-vladi`, EVM 9801).                                                                                                                |
| `VITE_EVM_RPC`, `VITE_REST`, `VITE_COSMOS_RPC`, `VITE_EXPLORER` | Optional endpoint overrides; defaults come from `@qorechain/sdk` presets.                                                                                                                          |
| `VITE_DEPLOY_BLOCK`                                             | Block the contract was deployed at; event scans start here (`0` = genesis).                                                                                                                        |
| `VITE_BACKEND_URL`                                              | Optional backend that pins encrypted notes to IPFS.                                                                                                                                                |
| `VITE_STORACHA_GATEWAY`                                         | Optional IPFS gateway used to fetch note backups (default `https://storacha.link`).                                                                                                                |
| `VITE_PROOF_FLAVOUR`                                            | `zk` (keccakZK) or `plain` (keccak). **Must match the deployed Barretenberg verifier.** `make gen-verifier` generates the non-zk keccak flavour, so use `plain` if you regenerate and redeploy it. |

## Using a wallet on QoreChain testnet

You can use the **QoreX wallet** on the QoreChain testnet (network ID `qorechain-diana`, EVM chain ID `9800`). To switch it to testnet mode:

- **Mobile app:** open **Settings** and toggle on **Use testnet (developers)**.
- **Browser extension:** tap the version number at the bottom of the popup **seven times** to reveal **Developer mode**, then select **Switch to testnet (diana)**.

> **Wallet requirement for the EVM lane:** only accounts added with **"Add an Ethereum account (coin 60)"** can send transactions on the EVM lane. A standard Cosmos-style account (coin type 118) cannot sign for its EVM address, even if it shows a `0x…` address. If EVM transactions fail to send from a wallet that otherwise looks correct, check the account's coin type first.

## Using the app

1. **Setup tab**
   1. Load an ML-DSA-87 key (derived from a wallet signature, or imported via mnemonic, QRC1 code or seed hex).
   2. Register that key on-chain (`MsgRegisterPQCKeyV2` with proof of possession) using Keplr, Leap, or a testnet mnemonic.
   3. Open an EVM authorisation window. Keep windows short and scoped to Umbra + fBTC / fETH / fUSD.
2. **Deposit / Swap / Withdraw / Yield.** Every proof-based action is also ML-DSA-87 signed over the contract's `*Digest` views.

Withdraw and swap recipients need **their own** registered ML-DSA-87 key, because the signature must verify against the key registered to that exact address.

### Converting native coins to ERC-20 (and PQC co-signing)

The app works with the ERC-20 form of fBTC. If you hold the token as a native coin, convert it first. Because QoreChain accounts use post-quantum keys, a transaction generated from the CLI must be **co-signed with your PQC key** after you generate it.

1. Generate the unsigned conversion transaction:

   ```bash
   qorechaind tx erc20 convert-coin 2000000erc20:0x4604e7E45b2ecdbfbDc157103f5B2b62cb16451A \
     --from <your-key> \
     --chain-id qorechain-diana \
     --gas 700000 --fees 70000uqor \
     --generate-only > tx1.json
   ```

   The coin denom is `erc20:<token address>`; the amount is in the token's base units (fBTC has 8 decimals).

2. Co-sign and broadcast it with your PQC key:

   ```bash
   qorechaind tx pqc cosign tx1.json \
     --from <your-key> \
     --pqc-key <your-pqc-key-name> \
     --chain-id qorechain-diana \
     --node $N -y
   ```

Opening an EVM window from the CLI follows the same pattern: generate a `MsgOpenEVMWindow` transaction with `--generate-only` (see `w.json` for an example), then run `qorechaind tx pqc cosign` on it.

### Loading a CLI-generated PQC key into the browser (testnet only)

If your PQC key was created with `qorechaind`, you can hand it to the app through session storage. This puts the **secret key on your clipboard**, so only do it with throwaway testnet keys.

```bash
PK=$(qorechaind query pqc account <qor1...address> --node $N -o json \
  | python3 -c 'import sys,json,base64;print(base64.b64decode(json.load(sys.stdin)["public_key"]).hex())')
SK=$(tr -d '\n' < ~/.qorechaind/pqc/<your-pqc-key-name>.dilithium)
echo "sessionStorage.setItem('umbra:pqc-keys', JSON.stringify({'<0x-evm-address-lowercase>': {pk:'0x$PK', sk:'0x$SK'}}))" | clip.exe   # WSL; use pbcopy / xclip elsewhere
```

Paste the copied line into the browser console on the Umbra tab.

## Notes (your deposit secrets)

Each deposit produces a note: `{ "nullifier": "0x…", "secret": "0x…", "commitment": "0x…" }`.

- **Anyone holding a note can withdraw it.** Treat it like a private key.
- Notes can be backed up as an encrypted envelope ([QoreSeal](https://www.npmjs.com/package/@qorechain/qoreseal): ML-KEM-1024 + X25519) pinned to IPFS. The encryption key is derived from a signature by the depositing wallet, so the same wallet can always decrypt it.
- To load a note in the Withdraw, Yield or Swap tabs: paste the IPFS CID and decrypt, paste the note JSON, or upload `umbra-note.json` / `umbra-recovery.json`.
- After decrypting a backup, **switch to your withdrawal wallet** before clicking "Use this note", so the on-chain transaction is not linked to the depositing wallet.

## Build, test and deploy

### Circuit and verifier

```bash
make build-circuit       # nargo build
make exec-circuit        # nargo execute witness
make prove-circuit       # bb prove (ultra_honk, keccak)
make gen-vk              # bb write_vk
make gen-verifier        # writes contract/src/verifier/HonkVerifier.sol
make artifacts           # copy circuit.json + ABIs into frontend/ and indexer/
```

### Contract

```bash
cd contract
forge install foundry-rs/forge-std OpenZeppelin/openzeppelin-contracts@v5.1.0   # if contract/lib is empty
cd ..
make build-contract
make test-contract       # forge test -vv
```

Deploy:

```bash
cp contract/.env.example contract/.env      # set PRIVATE_KEY, RPC_URL, VERIFIER, PQ_VERIFIER, PQ_REGISTRY
make deploy-verifier                         # put the printed address in contract/.env as VERIFIER
make deploy-contract
```

Token and oracle variables (`FBTC`, `FETH`, `FUSD`, `PRICE_FEED`) fall back to freshly deployed mocks when left empty; `VTOKEN` empty disables yield. `USE_PQ_MOCKS=true` deploys insecure PQ mocks for local demos only.

### Frontend

```bash
make frontend-typecheck
make frontend-build
make frontend-preview
```

## Limitations

- Unaudited; testnet only.
- The membership proof (UltraHonk over BN254) is not post-quantum.
- Oracle prices can be up to 14 days old (`MAX_ORACLE_AGE_SECS`), which is generous for testnet; tighten it and use a real price feed before mainnet.
- A deposit costs roughly 980k gas (ten Poseidon2 hashes in plain Solidity).
- Fixed denomination: every note is 1,000 sat of fBTC.

## License

MIT (see `LICENSE`).

