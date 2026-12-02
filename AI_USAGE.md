# AI Usage

This project was built with AI assistance. This file documents where and how.

## Tools

- **Claude (Anthropic)**, used through Claude Code / claude.ai.

## What AI was used for

- **Test maintenance:** updating `contract/test/PrivateSwap.t.sol` after the mock FETH price changed to $4,000 (new expected FETH amounts) and lowering `MIN_FETH_AMOUNT` in `PrivateSwap.sol` to 0.0001 FETH, since one 1,000 sat lot is worth only 0.00025 FETH at that price.
- **Documentation:** editing `README.md` (EVM-lane wallet requirement) and drafting the project description and "How it's made" text for the submission.
- **Review and planning:** mapping the project to hackathon categories, QoreChain kits and network features by reading `frontend/package.json` and the source imports.

## What was written and decided by the author

- Architecture and design: the fixed-denomination pool, the Noir membership circuit, the post-quantum authorization layer, the HTLC swap and the ERC-4626 yield flow.
- Smart contracts, circuit, frontend and deployment.
- Final review, testing and every decision to accept or reject AI suggestions.

## Verification

- AI-generated changes were reviewed by the author before being committed.
- Contract changes are covered by the Foundry test suite (`make test-contract`).
- The code is unaudited and for testnet use only.