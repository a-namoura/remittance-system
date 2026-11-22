// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Remittance} from "../contracts/Remittance.sol";

contract RemittanceTest is Test {
    Remittance private remittance;
    address private sender;
    address private receiver;
    address private other;
    address private newOwner;
    uint64 private expiresAt;
    uint256 private constant VALUE = 1 ether;

    function setUp() public {
        sender = makeAddr("sender");
        receiver = makeAddr("receiver");
        other = makeAddr("other");
        newOwner = makeAddr("newOwner");
        vm.deal(sender, 10 ether);
        remittance = new Remittance();
        expiresAt = uint64(block.timestamp + 1 hours);
    }

    function testDirectTransferEmitsEventAndCreditsReceiver() public {
        uint256 beforeBalance = receiver.balance;
        vm.expectEmit(true, true, false, true, address(remittance));
        emit Remittance.Transfer(sender, receiver, VALUE, block.timestamp);
        vm.prank(sender);
        remittance.transfer{value: VALUE}(payable(receiver));
        assertEq(receiver.balance, beforeBalance + VALUE);
    }

    function testDirectTransferRejectsInvalidInputs() public {
        vm.startPrank(sender);
        vm.expectRevert(Remittance.InvalidReceiver.selector);
        remittance.transfer{value: 1}(payable(address(0)));
        vm.expectRevert(Remittance.SelfTransfer.selector);
        remittance.transfer{value: 1}(payable(sender));
        vm.expectRevert(Remittance.ZeroAmount.selector);
        remittance.transfer(payable(receiver));
        vm.stopPrank();
    }

    function testEscrowStoresDataAndIncrementsIds() public {
        vm.expectEmit(true, true, true, true, address(remittance));
        emit Remittance.EscrowCreated(1, sender, receiver, VALUE, expiresAt);
        assertEq(createEscrow(), 1);
        vm.prank(sender);
        assertEq(remittance.createEscrow{value: 1}(receiver, expiresAt), 2);
        assertEq(remittance.nextTransactionId(), 3);

        (address actualSender, address actualReceiver, uint256 amount, uint64 expiry, Remittance.Status status) =
            remittance.transactions(1);
        assertEq(actualSender, sender);
        assertEq(actualReceiver, receiver);
        assertEq(amount, VALUE);
        assertEq(expiry, expiresAt);
        assertEq(uint256(status), uint256(Remittance.Status.Pending));
    }

    function testEscrowRejectsInvalidInputs() public {
        vm.startPrank(sender);
        vm.expectRevert(Remittance.InvalidReceiver.selector);
        remittance.createEscrow{value: 1}(address(0), expiresAt);
        vm.expectRevert(Remittance.SelfTransfer.selector);
        remittance.createEscrow{value: 1}(sender, expiresAt);
        vm.expectRevert(Remittance.ZeroAmount.selector);
        remittance.createEscrow(receiver, expiresAt);
        vm.expectRevert(Remittance.InvalidExpiry.selector);
        remittance.createEscrow{value: 1}(receiver, uint64(block.timestamp));
        vm.stopPrank();
    }

    function testOnlyReceiverCanClaimBeforeExpiry() public {
        uint256 id = createEscrow();
        vm.prank(other);
        vm.expectRevert(Remittance.NotReceiver.selector);
        remittance.claim(id);

        vm.expectEmit(true, true, false, true, address(remittance));
        emit Remittance.EscrowClaimed(id, receiver, VALUE);
        vm.prank(receiver);
        remittance.claim(id);
        assertEq(remittance.withdrawableBalances(receiver), VALUE);
        assertStatus(id, Remittance.Status.Claimed);
    }

    function testOnlySenderCanCancelAtExpiry() public {
        uint256 id = createEscrow();
        vm.prank(sender);
        vm.expectRevert(Remittance.TransactionNotExpired.selector);
        remittance.cancel(id);
        vm.warp(expiresAt);

        vm.prank(other);
        vm.expectRevert(Remittance.NotSender.selector);
        remittance.cancel(id);
        vm.expectEmit(true, true, false, true, address(remittance));
        emit Remittance.EscrowCancelled(id, sender, VALUE);
        vm.prank(sender);
        remittance.cancel(id);
        assertEq(remittance.withdrawableBalances(sender), VALUE);
        assertStatus(id, Remittance.Status.Cancelled);
    }

    function testRejectsExpiredUnknownAndFinalizedClaims() public {
        uint256 id = createEscrow();
        vm.warp(expiresAt);
        vm.prank(receiver);
        vm.expectRevert(Remittance.TransactionExpired.selector);
        remittance.claim(id);
        vm.startPrank(sender);
        remittance.cancel(id);
        vm.expectRevert(Remittance.TransactionNotPending.selector);
        remittance.cancel(id);
        vm.stopPrank();

        vm.prank(receiver);
        vm.expectRevert(Remittance.TransactionNotPending.selector);
        remittance.claim(999);
    }

    function testWithdrawalPaysReceiverAndClearsBalance() public {
        uint256 id = createEscrow();
        vm.startPrank(receiver);
        remittance.claim(id);
        uint256 beforeBalance = receiver.balance;
        vm.expectEmit(true, false, false, true, address(remittance));
        emit Remittance.Withdrawal(receiver, VALUE);
        remittance.withdraw();
        assertEq(receiver.balance, beforeBalance + VALUE);
        assertEq(remittance.withdrawableBalances(receiver), 0);
        assertEq(address(remittance).balance, 0);
        vm.expectRevert(Remittance.NoFundsToWithdraw.selector);
        remittance.withdraw();
        vm.stopPrank();
    }

    function testMultipleClaimsAccumulate() public {
        uint256 first = createEscrow();
        uint256 second = createEscrow();
        vm.startPrank(receiver);
        remittance.claim(first);
        remittance.claim(second);
        vm.stopPrank();
        assertEq(remittance.withdrawableBalances(receiver), 2 * VALUE);
    }

    function testRejectingRecipientRetainsWithdrawalCredit() public {
        uint256 id = createEscrow();
        vm.startPrank(receiver);
        remittance.claim(id);
        vm.etch(receiver, hex"60006000fd");
        vm.expectRevert(Remittance.TransferFailed.selector);
        remittance.withdraw();
        vm.stopPrank();
        assertEq(remittance.withdrawableBalances(receiver), VALUE);
    }

    function testOwnershipRestrictsAdminActions() public {
        assertEq(remittance.owner(), address(this));
        vm.prank(other);
        vm.expectRevert(Remittance.Unauthorized.selector);
        remittance.pause();
        vm.expectRevert(Remittance.InvalidOwner.selector);
        remittance.transferOwnership(address(0));
        vm.expectEmit(true, true, false, true, address(remittance));
        emit Remittance.OwnershipTransferred(address(this), newOwner);
        remittance.transferOwnership(newOwner);
        vm.expectRevert(Remittance.Unauthorized.selector);
        remittance.pause();
        vm.prank(newOwner);
        remittance.pause();
    }

    function testPauseBlocksNewCommitmentsButAllowsSettlement() public {
        uint256 id = createEscrow();
        vm.expectEmit(true, false, false, true, address(remittance));
        emit Remittance.Paused(address(this));
        remittance.pause();

        vm.startPrank(sender);
        vm.expectRevert(Remittance.ContractPaused.selector);
        remittance.transfer{value: VALUE}(payable(receiver));
        vm.expectRevert(Remittance.ContractPaused.selector);
        remittance.createEscrow{value: VALUE}(receiver, expiresAt);
        vm.stopPrank();
        vm.startPrank(receiver);
        remittance.claim(id);
        remittance.withdraw();
        vm.stopPrank();

        vm.expectRevert(Remittance.ContractPaused.selector);
        remittance.pause();
        vm.expectEmit(true, false, false, true, address(remittance));
        emit Remittance.Unpaused(address(this));
        remittance.unpause();
        vm.expectRevert(Remittance.ContractNotPaused.selector);
        remittance.unpause();
    }

    function createEscrow() private returns (uint256) {
        vm.prank(sender);
        return remittance.createEscrow{value: VALUE}(receiver, expiresAt);
    }

    function assertStatus(uint256 id, Remittance.Status expected) private view {
        (,,,, Remittance.Status status) = remittance.transactions(id);
        assertEq(uint256(status), uint256(expected));
    }
}
