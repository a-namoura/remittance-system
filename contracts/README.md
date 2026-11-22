# Remittance contracts

`contracts/Remittance.sol` implements direct native-asset transfers, timed
escrow, pull-payment withdrawals, pausing, and ownership transfer.
`test/Remittance.t.sol` covers those flows using Forge.

## Build and test

Install [Foundry v1.7.1](https://github.com/foundry-rs/foundry/releases/tag/v1.7.1)
and Node.js 22. From this directory:

```sh
npm ci --ignore-scripts
forge build
npm test
```

The npm lockfile pins the Solidity test library. Forge uses Solidity 0.8.28.
The production compiler profile enables the optimizer with 200 runs.

## Deploy to BNB Smart Chain Testnet

Complete [the release checklist](RELEASE_CHECKLIST.md) first. Set
`BSC_TESTNET_RPC_URL` in your shell and import the deployer into an encrypted
Foundry keystore with `cast wallet import bsc-testnet --interactive`.

Confirm the RPC reports chain ID 97 and simulate deployment:

```sh
cast chain-id --rpc-url "$BSC_TESTNET_RPC_URL"
FOUNDRY_PROFILE=production forge create contracts/Remittance.sol:Remittance \
  --rpc-url "$BSC_TESTNET_RPC_URL" --chain 97 --account bsc-testnet
```

After reviewing the simulation, repeat the deployment command with
`--broadcast`. Record the contract address and transaction hash in
`../blockchain/deployment.json`. Export the ABI and review it before updating
the shared artifact:

```sh
FOUNDRY_PROFILE=production forge inspect contracts/Remittance.sol:Remittance abi --json
```

For a transfer smoke test, set `REM_CONTRACT_ADDRESS` and `REM_TEST_RECEIVER`
and use the testnet signer:

```sh
cast send "$REM_CONTRACT_ADDRESS" "transfer(address)" "$REM_TEST_RECEIVER" \
  --value 0.001ether --rpc-url "$BSC_TESTNET_RPC_URL" --chain 97 --account bsc-testnet
```

For a local OP simulation, start `anvil --optimism` and point `cast send`
at its loopback RPC with a development-only account.
