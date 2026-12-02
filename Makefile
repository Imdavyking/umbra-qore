.PHONY: install-bun install-noir install-barretenberg build-circuit exec-circuit prove-circuit gen-vk gen-verifier \
	build-contract test-contract deploy-verifier deploy-contract artifacts \
	frontend-install frontend-env frontend-dev frontend-typecheck frontend-build frontend-preview run-app run-frontend \
	start stop indexer-start indexer-stop logs run-indexer

# Deployed PrivateSwap on QoreChain testnet (EVM 9800)
CONTRACT_ADDRESS ?= 0x4963D31CE653fF77D665dA373645688eFEB6d440

# ── Toolchain ────────────────────────────────────────────────────────────────
# Installers add their bin dir to ~/.bashrc, which the current shell has not read yet,
# so we call the freshly installed binaries by full path.

install-bun:
	curl -fsSL https://bun.sh/install | bash

install-noir:
	curl -L https://raw.githubusercontent.com/noir-lang/noirup/refs/heads/main/install | bash
	$$HOME/.nargo/bin/noirup --version 1.0.0-beta.16

install-barretenberg:
	curl -L https://raw.githubusercontent.com/AztecProtocol/aztec-packages/refs/heads/next/barretenberg/bbup/install | bash
	$$HOME/.bb/bbup --noir-version 1.0.0-beta.16

# ── Circuit ──────────────────────────────────────────────────────────────────

build-circuit:
	cd circuit && nargo build

exec-circuit:
	cd circuit && nargo execute witness

prove-circuit:
	bb prove --scheme ultra_honk --oracle_hash keccak -b ./circuit/target/circuit.json -w ./circuit/target/witness.gz -o ./circuit/target

gen-vk:
	bb write_vk --scheme ultra_honk --oracle_hash keccak -b ./circuit/target/circuit.json -o ./circuit/target

# Solidity verifier (EVM). Needs the vk from gen-vk, which must use --oracle_hash keccak.
# This is the NON-zk keccak flavour -> the frontend must run with VITE_PROOF_FLAVOUR=plain (its default).
gen-verifier:
	mkdir -p ./contract/src/verifier
	bb write_solidity_verifier -k ./circuit/target/vk -o ./contract/src/verifier/HonkVerifier.sol

# ── Contract (Foundry) ──────────────────────────────────────────────────────

build-contract:
	cd contract && forge build

test-contract:
	cd contract && forge test -vv

# Deploys the generated verifier. Put the printed address in contract/.env as VERIFIER.
deploy-verifier:
	cd contract && set -a && . ./.env && set +a && \
	forge create src/verifier/HonkVerifier.sol:HonkVerifier --rpc-url "$$RPC_URL" --private-key "$$PRIVATE_KEY" --broadcast

# Deploys PrivateSwap (needs VERIFIER, PQ_VERIFIER, PQ_REGISTRY in contract/.env).
deploy-contract:
	cd contract && set -a && . ./.env && set +a && \
	forge script script/Deploy.s.sol --rpc-url "$$RPC_URL" --broadcast

# ── Frontend / indexer artifacts ─────────────────────────────────────────────
# The frontend only needs the compiled circuit (no vk: the verifier lives on-chain, and its ABI is
# the hand-written one in frontend/src/qore/abi.ts). The full ABI is still exported for the indexer
# and as frontend/src/assets/json/private_swap.abi.json for diffing against abi.ts after contract changes.

artifacts:
	cp ./circuit/target/circuit.json ./frontend/src/assets/circuit.json
	mkdir -p ./frontend/src/assets/json ./indexer/src/abis
	jq .abi ./contract/out/PrivateSwap.sol/PrivateSwap.json > ./indexer/src/abis/private_swap.abi.json
	jq .abi ./contract/out/PrivateSwap.sol/PrivateSwap.json > ./frontend/src/assets/json/private_swap.abi.json

# ── Frontend (QoreChain, yarn) ────────────────────────────────────────────────

frontend-install:
	cd frontend && yarn

# Creates frontend/.env from the example (kept if it already exists) and pins the contract address.
frontend-env:
	cd frontend && test -f .env || cp .env.example .env
	cd frontend && sed -i 's|^VITE_CONTRACT_ADDRESS=.*|VITE_CONTRACT_ADDRESS=$(CONTRACT_ADDRESS)|' .env

frontend-dev: frontend-env
	cd frontend && yarn dev

frontend-typecheck:
	cd frontend && npx tsc -p tsconfig.app.json --noEmit

frontend-build: frontend-env
	cd frontend && yarn build

frontend-preview:
	cd frontend && yarn preview

run-app: frontend-dev

run-frontend: frontend-install frontend-dev

# ── Docker stack ─────────────────────────────────────────────────────────────

start:
	docker compose up --build

stop:
	docker compose down

indexer-start:
	cd indexer && docker compose up --build

indexer-stop:
	cd indexer && docker compose down

logs:
	docker compose logs -f

# ── Local dev (no Docker) ────────────────────────────────────────────────────

run-indexer:
	cd indexer && yarn install && yarn dev