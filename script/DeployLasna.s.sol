// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console} from "forge-std/Script.sol";
import {PaydayReactive} from "../src/PaydayReactive.sol";

/// @notice Deploy PaydayReactive to Reactive Lasna (chain 5318007).
/// @dev Run: source .env && forge script script/DeployLasna.s.sol \
///        --rpc-url $LASNA_RPC_URL --broadcast --private-key $PRIVATE_KEY
///      The deployer must hold lREACT. Fund the contract at deploy time via
///      REACTIVE_FUND_LREACT (in whole lREACT, default 1). Get lREACT by sending
///      Sepolia ETH to 0x9b9BB25f1A81078C544C829c5EB7822d747Cf434 (1 ETH -> 100 lREACT).
contract DeployLasna is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        uint256 fundLreact = vm.envOr("REACTIVE_FUND_LREACT", uint256(1));

        vm.startBroadcast(deployerKey);
        PaydayReactive reactive = new PaydayReactive{value: fundLreact * 1 ether}();
        vm.stopBroadcast();

        console.log("PaydayReactive (Lasna):", address(reactive));
        console.log("Deployer:", vm.addr(deployerKey));
        console.log("Funded with lREACT:", fundLreact);
        console.log("Next: deploy the vault on Sepolia with REACTIVE_ADDRESS=%s", address(reactive));
    }
}
