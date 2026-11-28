// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console} from "forge-std/Script.sol";
import {PaydayReactive} from "../src/PaydayReactive.sol";

/// @notice Wire the deployed PaydayReactive to its vault + register the schedule.
/// @dev Called by script/deploy.sh step 3. Args: reactive, vault, scheduleId, ticksPerPeriod.
contract WireUp is Script {
    function run(address reactive_, address vault_, uint256 scheduleId_, uint256 ticksPerPeriod_) external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerKey);
        PaydayReactive reactive = PaydayReactive(payable(reactive_));
        reactive.setTarget(11155111, vault_);
        reactive.registerSchedule(scheduleId_, ticksPerPeriod_);
        vm.stopBroadcast();
        console.log("Wired reactive to vault");
        console.log("Reactive:", reactive_);
        console.log("Vault:", vault_);
        console.log("Schedule id:", scheduleId_);
        console.log("Ticks per period:", ticksPerPeriod_);
    }
}
