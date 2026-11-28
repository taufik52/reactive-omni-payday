// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console} from "forge-std/Script.sol";
import {PaydayToken} from "../src/PaydayToken.sol";
import {PaydayVault} from "../src/PaydayVault.sol";
import {IPayable} from "reactive-lib/interfaces/IPayable.sol";

/// @notice Deploy PaydayToken + PaydayVault to Ethereum Sepolia (chain 11155111),
///         create one demo schedule and fund the vault.
/// @dev Run: source .env && REACTIVE_ADDRESS=0x... forge script script/DeploySepolia.s.sol \
///        --rpc-url $SEPOLIA_RPC_URL --broadcast --private-key $PRIVATE_KEY
///      Env knobs (see .env.example):
///        REACTIVE_ADDRESS   — PaydayReactive on Lasna (required)
///        RECIPIENT          — who receives the recurring payments (default: deployer)
///        AMOUNT_PER_PERIOD  — PAYD per payment, in whole tokens (default 100)
///        VAULT_TOKEN_SUPPLY — PAYD minted + deposited to the vault (default 10000)
///        VAULT_FUND_ETH     — Sepolia ETH sent to the vault for callback gas, in wei (default 0.02 ether)
contract DeploySepolia is Script {
    /// @notice Sepolia callback proxy (docs: origins-and-destinations).
    address internal constant SEPOLIA_CALLBACK_PROXY = 0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4;

    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        address reactive = vm.envAddress("REACTIVE_ADDRESS");
        address recipient = vm.envOr("RECIPIENT", deployer);
        uint256 amountPerPeriod = vm.envOr("AMOUNT_PER_PERIOD", uint256(100)) * 1 ether;
        uint256 vaultSupply = vm.envOr("VAULT_TOKEN_SUPPLY", uint256(10_000)) * 1 ether;
        uint256 vaultFundEth = vm.envOr("VAULT_FUND_ETH", uint256(0.02 ether));

        vm.startBroadcast(deployerKey);

        PaydayToken token = new PaydayToken();
        token.mint(deployer, vaultSupply);

        PaydayVault vault = new PaydayVault{value: vaultFundEth}(IPayable(payable(SEPOLIA_CALLBACK_PROXY)), reactive);

        token.approve(address(vault), vaultSupply);
        vault.fund(address(token), vaultSupply);

        uint256 scheduleId = vault.createSchedule(address(token), recipient, amountPerPeriod);

        vm.stopBroadcast();

        console.log("PaydayToken (Sepolia):", address(token));
        console.log("PaydayVault (Sepolia):", address(vault));
        console.log("Schedule id:", scheduleId);
        console.log("Recipient:", recipient);
        console.log("Amount per period (PAYD):", amountPerPeriod / 1 ether);
        console.log("Vault token balance (PAYD):", vaultSupply / 1 ether);
        console.log("Next: reactive.setTarget(11155111, vault) + registerSchedule(scheduleId, ticksPerPeriod)");
    }
}
