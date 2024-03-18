# StLove

StLove holds ERC-721s for a fixed period and pays one reward per stake. Each collection can use a prefunded ERC-20 or a newly issued Coin.

## Staking and rewards

Approve StakingLove, then call `stake` or `StakeBunch`. Only the recorded staker can claim or exit. Batches succeed or revert together. Direct safe transfers are rejected. The owner can recover untracked NFTs sent via plain `transferFrom`, but cannot use recovery for an active stake.

The initial lock is 120 seconds. Each stake records its own unlock time, token and rate. Changes apply to new stakes. A collection without a reward program allows custody only. To earn rewards after configuration, start a new stake.

| Mode | Setup | Claim |
| --- | --- | --- |
| Existing ERC-20 | The owner sets `updateCollectionToken` and `setDaoValue`, then funds StakingLove directly. | `collectRewards` pays the configured number of base units per full day. |
| Factory-issued Coin | The owner calls `createPool`. | `mintRewards` mints 10 base units per full day, matching the original test. |

Claim after the lock expires and at least one full day accrues. A zero payout or failed transfer leaves the claim available. Claiming ends accrual for that stake. Unstaking clears the record and forfeits any unclaimed reward. An underfunded pool cannot prevent a mature exit.

The owner controls reward funding and can withdraw balances. External rewards require ordinary ERC-20 transfers with exact balance changes. Use only trusted NFT collections and reward tokens. No reserve is earmarked for individual claims.

## Creating a pool

The deployer owns StakingLove. Ownership is transferable and cannot be renounced. The bundled UltraPlonk circuit has zero public inputs, so its proof cannot bind a wallet or collection. Pool creation requires owner authorization in addition to the proof. A permissionless design would need a different authorization scheme.

1. Call `calculateCommitmentHash(name, salt)` and `commit(hash)` from the owner address. Names must contain 1–31 bytes and cannot end in a zero byte.
2. Wait at least one minute and at most one day. Call `createPool` with StakingLove itself as the minter, the original name and salt, and a valid proof. A successful creation consumes the commitment.
3. For a 100% team allocation send zero ETH. Otherwise send ETH for initial liquidity. Coin uses the Ethereum mainnet Uniswap V2 router, factory and WETH addresses. It verifies the full allocation and the LP balance increase in the creation transaction.
4. The owner can use `withdrawTokens` to transfer the team allocation to the current owner. After the lock, `withdrawLP(collection)` releases LP tokens to the owner.

These are changes for new deployments. Existing deployments and their storage do not change.

## Build and tests

The repository includes its Solidity dependencies. With Foundry and solc 0.8.24 installed locally, run

```sh
forge fmt --check
forge build --offline --sizes
forge test --offline --fuzz-runs 1024
```

By default, the tests use the bundled verifier and proof with a local Uniswap router fixture. The invariant suite checks ERC-721 custody, timestamps and payments against an independent model. The generated verifier is excluded from formatting. The compiler reports its assembly-read proof parameter as unused.

The optional second suite runs the published Uniswap V2 factory, Router02 and WETH9 bytecode in a fresh local EVM. It needs npm for the fixtures. It uses no RPC or wallet.

```sh
npm ci --prefix fixtures-v2 --ignore-scripts
STLOVE_LOCAL_V2=true forge test --offline --match-test 'test(DeployFactory|Pool)'
```

For an optional fork check at Ethereum block 17,220,629, set `MAINNET_RPC_URL` to an archive endpoint in your environment, then run

```sh
STLOVE_MAINNET_FORK=true forge test --match-test testDeployFactoryAndWithdrawLockedLiquidity -vv
```
