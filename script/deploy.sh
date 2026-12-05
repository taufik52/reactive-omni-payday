#!/usr/bin/env bash
# Payday deploy pipeline (testnet only, no mainnet funds).
# Usage:
#   1. cp .env.example .env  (fill PRIVATE_KEY with the FRESH testnet deployer key)
#   2. Fund the deployer with Sepolia ETH (faucet) + lREACT (see README)
#   3. bash script/deploy.sh
# The script NEVER prints the private key.
set -euo pipefail
cd "$(dirname "$0")/.."

set -a
# shellcheck disable=SC1091
source .env
set +a

FORGE="$HOME/.foundry/bin/forge"

echo "== [1/4] Deploy PaydayReactive to Lasna =="
$FORGE script script/DeployLasna.s.sol \
  --rpc-url "$LASNA_RPC_URL" \
  --broadcast \
  --start-fresh \
  --private-key "$PRIVATE_KEY" \
  2>&1 | tee deployments-lasna.log

REACTIVE_ADDRESS=$(grep -oE "PaydayReactive \(Lasna\): 0x[0-9a-fA-F]{40}" deployments-lasna.log | grep -oE "0x[0-9a-fA-F]{40}" | head -1)
if [ -z "$REACTIVE_ADDRESS" ]; then
  echo "ERROR: could not parse PaydayReactive address from deployments-lasna.log" >&2
  exit 1
fi
echo "Reactive address: $REACTIVE_ADDRESS"

echo "== [2/4] Deploy PaydayToken + PaydayVault to Sepolia =="
REACTIVE_ADDRESS="$REACTIVE_ADDRESS" $FORGE script script/DeploySepolia.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" \
  --broadcast \
  --private-key "$PRIVATE_KEY" \
  2>&1 | tee deployments-sepolia.log

VAULT_ADDRESS=$(grep -oE "PaydayVault \(Sepolia\): 0x[0-9a-fA-F]{40}" deployments-sepolia.log | grep -oE "0x[0-9a-fA-F]{40}" | head -1)
SCHEDULE_ID=$(grep -oE "Schedule id: [0-9]+" deployments-sepolia.log | grep -oE "[0-9]+" | head -1)
if [ -z "$VAULT_ADDRESS" ] || [ -z "$SCHEDULE_ID" ]; then
  echo "ERROR: could not parse vault address / schedule id from deployments-sepolia.log" >&2
  exit 1
fi
echo "Vault address: $VAULT_ADDRESS | schedule: $SCHEDULE_ID"

echo "== [3/4] Wire reactive -> vault (setTarget) =="
$FORGE script script/WireUp.s.sol \
  --rpc-url "$LASNA_RPC_URL" \
  --broadcast \
  --private-key "$PRIVATE_KEY" \
  --sig "run(address,address,uint256,uint256)" \
  "$REACTIVE_ADDRESS" "$VAULT_ADDRESS" "$SCHEDULE_ID" "${TICKS_PER_PERIOD:-1}" \
  2>&1 | tee deployments-wireup.log

echo "== [4/4] Done =="
echo "Reactive (Lasna):  $REACTIVE_ADDRESS"
echo "Vault (Sepolia):   $VAULT_ADDRESS"
echo "Schedule id:       $SCHEDULE_ID"
echo "Watch Lasna:  https://lasna.reactscan.net/address/$REACTIVE_ADDRESS"
echo "Watch Sepolia: https://sepolia.etherscan.io/address/$VAULT_ADDRESS"
