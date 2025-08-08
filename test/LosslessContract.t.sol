// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.8.2 <0.9.0;

import {Test} from "lib/forge-std/src/Test.sol";
import {LosslessContract} from "../src/LosslessContract.sol";
import "../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

contract UniqueBidToken is ERC20 {
    constructor() ERC20("Unique Bid Token", "UBT") {
        _mint(msg.sender, 1000000 * 10**decimals());
    }
}

contract LosslessContractTest is Test {
    UniqueBidToken public bidToken;
    LosslessContract public losslessContract;
    
    address internal _creator = address(0x1001);
    address internal _participantX = address(0x2002);
    address internal _participantY = address(0x3003);
    address internal _participantZ = address(0x4004);
    
    function setUp() public {
        vm.startPrank(_creator);
        bidToken = new UniqueBidToken(); // This already mints to _creator
        losslessContract = new LosslessContract(address(bidToken), "Exclusive Digital Art", 86400);
        vm.stopPrank();
        
        // Distribute from creator's initial balance
        vm.prank(_creator);
        bidToken.transfer(_participantX, 50000);
        
        vm.prank(_creator);
        bidToken.transfer(_participantY, 50000);
        
        vm.prank(_creator);
        bidToken.transfer(_participantZ, 50000);
    }
    
    function testInitialSetup() public view {
        assertEq(losslessContract.auctionCreator(), _creator);
        assertEq(losslessContract.topBidAmount(), 0);
        assertEq(losslessContract.currentLeader(), address(0));
        assertFalse(losslessContract.isAuctionClosed());
    }
    
    function testInitialOffer() public {
        vm.startPrank(_participantX);
        bidToken.approve(address(losslessContract), 5000);
        losslessContract.submitOffer(5000);
        vm.stopPrank();
        
        assertEq(losslessContract.currentLeader(), _participantX);
        assertEq(losslessContract.topBidAmount(), 5000);
        assertEq(bidToken.balanceOf(_participantX), 50000 - 5000);
    }
    
    function testCompetingOfferWithReimbursement() public {
        // Participant X makes first offer
        vm.startPrank(_participantX);
        bidToken.approve(address(losslessContract), 5000);
        losslessContract.submitOffer(5000);
        vm.stopPrank();
        
        // Participant Y makes higher offer
        vm.startPrank(_participantY);
        bidToken.approve(address(losslessContract), 8000);
        losslessContract.submitOffer(8000);
        vm.stopPrank();
        
        // Verify new leader and bid amount
        assertEq(losslessContract.currentLeader(), _participantY);
        assertEq(losslessContract.topBidAmount(), 8000 - 800); // 7200 (8000 - 10%)
        
        // Verify reimbursement for _participantX
        assertEq(losslessContract.checkClaimable(_participantX), 5000 + 800); // 5800
        
        // Participant X claims reimbursement
        vm.prank(_participantX);
        losslessContract.retrieveFunds();
        
        assertEq(bidToken.balanceOf(_participantX), 50000 - 5000 + 5800); // original - bid + reimbursement
        assertEq(bidToken.balanceOf(_participantY), 50000 - 8000); // original - bid
    }
    
    function testMultipleOfferChain() public {
        // Initial offer
        vm.startPrank(_participantX);
        bidToken.approve(address(losslessContract), 5000);
        losslessContract.submitOffer(5000);
        vm.stopPrank();
        
        // Second offer
        vm.startPrank(_participantY);
        bidToken.approve(address(losslessContract), 8000);
        losslessContract.submitOffer(8000);
        vm.stopPrank();
        
        // Third offer
        vm.startPrank(_participantZ);
        bidToken.approve(address(losslessContract), 12000);
        losslessContract.submitOffer(12000);
        vm.stopPrank();
        
        // Verify final state
        assertEq(losslessContract.currentLeader(), _participantZ);
        assertEq(losslessContract.topBidAmount(), 12000 - 1200); // 10800 (12000 - 10%)
        
        // Verify reimbursements
        assertEq(losslessContract.checkClaimable(_participantX), 5000 + 800); // 5800
        assertEq(losslessContract.checkClaimable(_participantY), 7200 + 1200); // 8400 (7200 refund + 1200 incentive)
        
        // Claim reimbursements
        vm.prank(_participantX);
        losslessContract.retrieveFunds();
        assertEq(bidToken.balanceOf(_participantX), 50000 - 5000 + 5800); // 50800
        
        vm.prank(_participantY);
        losslessContract.retrieveFunds();
        assertEq(bidToken.balanceOf(_participantY), 50000 - 8000 + 8400); // 50400
        
        assertEq(bidToken.balanceOf(_participantZ), 50000 - 12000); // 38000
    }
    
    function testAuctionFinalization() public {
        // Make offers
        vm.startPrank(_participantX);
        bidToken.approve(address(losslessContract), 5000);
        losslessContract.submitOffer(5000);
        vm.stopPrank();
        
        vm.startPrank(_participantY);
        bidToken.approve(address(losslessContract), 8000);
        losslessContract.submitOffer(8000);
        vm.stopPrank();
        
        // Advance time
        vm.warp(block.timestamp + 86400 + 1);
        
        // Finalize auction
        vm.prank(_creator);
        losslessContract.finalizeAuction();
        
        assertTrue(losslessContract.isAuctionClosed());
        assertEq(bidToken.balanceOf(_creator), 0 + 7200); // 7200 (8000 - 10%)
        
        // Verify no more offers accepted
        vm.startPrank(_participantZ);
        bidToken.approve(address(losslessContract), 15000);
        vm.expectRevert("Bidding period concluded");
        losslessContract.submitOffer(15000);
        vm.stopPrank();
    }
    
    function testDeadlineExtension() public {
        uint256 originalDeadline = losslessContract.biddingDeadline();
        
        vm.prank(_creator);
        losslessContract.prolongAuction(86400); // Extend by 1 day
        
        assertEq(losslessContract.biddingDeadline(), originalDeadline + 86400);
    }
    
    function testRevertWhenBiddingAfterDeadline() public {
        vm.warp(block.timestamp + 86400 + 1);
        
        vm.startPrank(_participantX);
        bidToken.approve(address(losslessContract), 5000);
        vm.expectRevert("Bidding period concluded");
        losslessContract.submitOffer(5000);
        vm.stopPrank();
    }
    
    function testRevertWhenBidNotHigherThanCurrent() public {
        vm.startPrank(_participantX);
        bidToken.approve(address(losslessContract), 5000);
        losslessContract.submitOffer(5000);
        vm.stopPrank();
        
        vm.startPrank(_participantY);
        bidToken.approve(address(losslessContract), 5000);
        vm.expectRevert("Offer must surpass current best");
        losslessContract.submitOffer(5000);
        vm.stopPrank();
    }
    
    function testRevertWhenNoncreatorFinalizes() public {
        // First advance time past auction deadline
        vm.warp(block.timestamp + 86400 + 1);
        
        // Then attempt finalization
        vm.prank(_participantX);
        vm.expectRevert("Only creator can finalize");
        losslessContract.finalizeAuction();
    }
}