// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {PaydayToken} from "../src/PaydayToken.sol";
import {PaydayVault} from "../src/PaydayVault.sol";
import {PaydayReactive} from "../src/PaydayReactive.sol";
import {IReactive} from "reactive-lib/interfaces/IReactive.sol";
import {IPayable} from "reactive-lib/interfaces/IPayable.sol";
import {ISubscriptionService} from "reactive-lib/interfaces/ISubscriptionService.sol";

/// @notice Unit tests for the Payday contracts. No live network needed.
/// @dev Built against reactive-lib v0.2.0: the reactive contract talks to the
///      legacy system contract at 0x0000000000000000000000000000000000fffFfF,
///      which has no code in tests, so subscribe() calls succeed as no-ops and
///      callbacks are just emitted Callback events. react() is driven directly
///      with vm.prank(LEGACY_SYSTEM) and a hand-built LogRecord (v0.2.0 fields).
contract PaydayTest is Test {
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
        // The legacy system contract has no code in the test env, and this
        // Foundry version reverts high-level calls to code-less addresses.
        // Mock subscribe/unsubscribe as no-ops (on Lasna the real system
        // contract answers them).
        vm.mockCall(
            LEGACY_SYSTEM, abi.encodeWithSelector(ISubscriptionService.subscribe.selector), abi.encode()
        );
        vm.mockCall(
            LEGACY_SYSTEM, abi.encodeWithSelector(ISubscriptionService.unsubscribe.selector), abi.encode()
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
            chain_id: 5318007,
            _contract: LEGACY_SYSTEM,
            topic_0: CRON100_TOPIC_0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: abi.encode(blockNumber_),
            block_number: blockNumber_,
            op_code: 1,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });
    }

    function testReactRequestsPaymentEveryTickWhenPeriodIsOne() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 1);

        vm.expectEmit(true, false, false, true, address(reactive));
        emit PaymentRequested(id, 12345);

        vm.prank(LEGACY_SYSTEM);
        reactive.react(_cronLog(12345));
        assertEq(reactive.ticksSeen(), 1);
    }

    function testReactCountsTicksAndPaysEverySecondTick() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 2);

        // Tick 1: counted, no payment requested.
        vm.prank(LEGACY_SYSTEM);
        reactive.react(_cronLog(100));
        assertEq(reactive.ticksSeen(), 1);

        // Tick 2: due -> payment requested.
        vm.expectEmit(true, false, false, true, address(reactive));
        emit PaymentRequested(id, 101);
        vm.prank(LEGACY_SYSTEM);
        reactive.react(_cronLog(101));
        assertEq(reactive.ticksSeen(), 2);
    }

    function testReactIgnoresNonCronTopics() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 1);

        IReactive.LogRecord memory log = _cronLog(200);
        log.topic_0 = OTHER_TOPIC;

        vm.prank(LEGACY_SYSTEM);
        reactive.react(log);
        assertEq(reactive.ticksSeen(), 0);
    }

    function testReactRevertsForNonSystemCaller() public {
        vm.prank(STRANGER);
        vm.expectRevert();
        reactive.react(_cronLog(300));
    }

    function testRegisterScheduleRevertsOnZeroPeriod() public {
        vm.expectRevert("PaydayReactive: ticksPerPeriod must be > 0");
        reactive.registerSchedule(0, 0);
    }

    function testUnregisterStopsPayments() public {
        uint256 id = vault.createSchedule(address(token), RECIPIENT, 100 ether);
        reactive.registerSchedule(id, 1);
        reactive.unregisterSchedule(id);

        vm.prank(LEGACY_SYSTEM);
        reactive.react(_cronLog(400));
        assertEq(reactive.ticksSeen(), 1); // tick counted, but no payment
    }
}
