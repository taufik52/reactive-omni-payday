// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {PaydayToken} from "../src/PaydayToken.sol";
import {PaydayVault} from "../src/PaydayVault.sol";
import {PaydayReactive} from "../src/PaydayReactive.sol";
import {IReactive} from "@reactive/src/interfaces/IReactive.sol";
import {ISystemContract} from "@reactive/src/interfaces/ISystemContract.sol";
import {IPayable} from "reactive-lib/interfaces/IPayable.sol";
import {ISubscriptionService} from "@reactive/src/interfaces/ISubscriptionService.sol";

/// @notice Unit tests for the Payday contracts. No live network needed.
/// @dev Built against reactive-lib-omni (the Omni-fork library): the reactive
///      contract talks to the Omni system contract at
///      0x8888888888888888888888888888888888888888, which has no code in tests,
///      so subscribe()/unsubscribe()/requestCallbackV_1_0() calls are mocked as
///      no-ops (on Lasna the real system contract answers them). react() is
///      driven directly with vm.prank(OMNI_SYSTEM) and a hand-built LogRecord
///      (Omni field names: chainId, topic0, blockNumber, ...).
///      The v1 built on reactive-lib v0.2.0 (legacy system 0x000...fffFfF) was
///      deployed 2026-12-05 and DIED on its first tick: react() reverted
///      (legacy guard rejected the Omni caller) and the subscription went
///      INACTIVE. Do NOT go back to the legacy library on Lasna.
contract PaydayTest is Test {
    address internal constant OMNI_SYSTEM = 0x8888888888888888888888888888888888888888;
    address internal constant LEGACY_SYSTEM = 0x0000000000000000000000000000000000fffFfF;
    uint256 internal constant CRON100_TOPIC_0 = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;
    uint256 internal constant OTHER_TOPIC = 0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef;

    address internal constant PROXY = address(0xBEEF);
    address internal constant RECIPIENT = address(0xCAFE);
    address internal constant STRANGER = address(0x1234);

    PaydayToken internal token;
    PaydayVault internal vault;
    PaydayReactive internal reactive;

    event PaymentRequested(uint256 indexed scheduleId, uint256 blockNumber);
    event Paid(uint256 indexed scheduleId, address indexed recipient, uint256 amount, uint256 paymentsCount);

    function setUp() public {
        // The Omni system contract has no code in the test env, and this
        // Foundry version reverts high-level calls to code-less addresses.
        // Mock subscribe/unsubscribe/requestCallbackV_1_0 as no-ops (on Lasna
        // the real system contract answers them).
        vm.mockCall(
            OMNI_SYSTEM, abi.encodeWithSelector(ISubscriptionService.subscribe.selector), abi.encode()
        );
        vm.mockCall(
            OMNI_SYSTEM, abi.encodeWithSelector(ISubscriptionService.unsubscribe.selector), abi.encode()
        );
        vm.mockCall(
            OMNI_SYSTEM, abi.encodeWithSelector(ISystemContract.requestCallbackV_1_0.selector), abi.encode()
        );

        token = new PaydayToken();
        // Deploy the reactive contract first: the vault needs its address as
        // the authorized callback sender at construction.
        reactive = new PaydayReactive();
        vault = new PaydayVault(IPayable(payable(PROXY)), address(reactive));
        // Fund the vault with demo tokens.
        token.mint(address(this), 1_000_000 ether);
        token.approve(address(vault), 1_000_000 ether);
        // Wire the reactive contract at the vault (Sepolia chain id 11155111).
        reactive.setTarget(11155111, address(vault));
    }

    // ---- Vault ----

    function testCreateSchedule() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        assertEq(id, 0);
        (address t, address r, uint256 amt, bool active,,) = vault.schedules(id);
        assertEq(t, address(token));
        assertEq(r, RECIPIENT);
        assertEq(amt, 100 ether);
        assertTrue(active);
    }

    function testCreateScheduleRevertsOnZeroAmount() public {
        vm.expectRevert("PaydayVault: amount zero");
        vault.createSchedule(address(token), RECIPIENT, 0);
    }

    function testFundAndPayViaCallback() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        vault.fund(address(token), 500 ether);
        assertEq(token.balanceOf(address(vault)), 500 ether);

        vm.expectEmit(true, true, false, true, address(vault));
        emit Paid(id, RECIPIENT, 100 ether, 1);

        vm.prank(PROXY);
        vault.pay(address(reactive), id);

        assertEq(token.balanceOf(RECIPIENT), 100 ether);
        assertEq(token.balanceOf(address(vault)), 400 ether);
        (,,,, uint256 totalPaid, uint256 count) = vault.schedules(id);
        assertEq(totalPaid, 100 ether);
        assertEq(count, 1);
    }

    function testPayRevertsForNonProxyCaller() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        vault.fund(address(token), 500 ether);
        vm.prank(STRANGER);
        vm.expectRevert();
        vault.pay(address(reactive), id);
    }

    function testPayRevertsForWrongRvmId() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        vault.fund(address(token), 500 ether);
        vm.prank(PROXY);
        vm.expectRevert();
        vault.pay(STRANGER, id);
    }

    function testPayRevertsWhenVaultUnderfunded() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        // No funding on purpose.
        vm.prank(PROXY);
        vm.expectRevert("PaydayVault: insufficient vault balance");
        vault.pay(address(reactive), id);
    }

    function testPayRevertsAfterCancel() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        vault.fund(address(token), 500 ether);
        vault.cancelSchedule(id);
        vm.prank(PROXY);
        vm.expectRevert("PaydayVault: schedule inactive");
        vault.pay(address(reactive), id);
    }

    // ---- Reactive ----

    function _cronLog(uint256 blockNumber_) internal pure returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: 5318007,
            contractAddress: LEGACY_SYSTEM,
            topic0: CRON100_TOPIC_0,
            topic1: 0,
            topic2: 0,
            topic3: 0,
            data: abi.encode(blockNumber_),
            blockNumber: blockNumber_,
            opCode: 1,
            blockHash: 0,
            txHash: 0,
            logIndex: 0
        });
    }

    function testReactRequestsPaymentEveryTickWhenPeriodIsOne() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 1);

        vm.expectEmit(true, false, false, true, address(reactive));
        emit PaymentRequested(id, 12345);

        vm.prank(OMNI_SYSTEM);
        reactive.react(_cronLog(12345));
        assertEq(reactive.ticksSeen(), 1);
    }

    function testReactCountsTicksAndPaysEverySecondTick() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 2);

        // Tick 1: counted, no payment requested.
        vm.prank(OMNI_SYSTEM);
        reactive.react(_cronLog(100));
        assertEq(reactive.ticksSeen(), 1);

        // Tick 2: due -> payment requested.
        vm.expectEmit(true, false, false, true, address(reactive));
        emit PaymentRequested(id, 101);
        vm.prank(OMNI_SYSTEM);
        reactive.react(_cronLog(101));
        assertEq(reactive.ticksSeen(), 2);
    }

    function testReactIgnoresNonCronTopics() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 1);

        IReactive.LogRecord memory log = _cronLog(200);
        log.topic0 = OTHER_TOPIC;

        vm.prank(OMNI_SYSTEM);
        reactive.react(log);
        assertEq(reactive.ticksSeen(), 0);
    }

    function testReactRevertsForNonSystemCaller() public {
        vm.prank(STRANGER);
        vm.expectRevert();
        reactive.react(_cronLog(300));
    }

    function testReactRevertsForLegacySystemCaller() public {
        // Regression test for the v1 death: the legacy system contract must NOT
        // be able to drive react() on the Omni build.
        vm.prank(LEGACY_SYSTEM);
        vm.expectRevert();
        reactive.react(_cronLog(301));
    }

    function testRegisterScheduleRevertsOnZeroPeriod() public {
        vm.expectRevert("PaydayReactive: ticksPerPeriod must be > 0");
        reactive.registerSchedule(0, 0);
    }

    function testUnregisterStopsPayments() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 1);
        reactive.unregisterSchedule(id);

        vm.prank(OMNI_SYSTEM);
        reactive.react(_cronLog(400));
        assertEq(reactive.ticksSeen(), 1); // tick counted, but no payment
    }
}
