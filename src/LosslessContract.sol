// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.8.2 <0.9.0;

import "../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import "../lib/openzeppelin-contracts/contracts/security/ReentrancyGuard.sol";

contract LosslessContract is ReentrancyGuard {
    IERC20 public immutable premiumToken;
    address public immutable auctionCreator;
    string public auctionItem;
    
    uint256 public biddingDeadline;
    bool public isAuctionClosed;
    
    address public currentLeader;
    uint256 public topBidAmount;
    
    mapping(address => uint256) public claimableFunds;
    
    event NewLeaderDeclared(address indexed participant, uint256 offer);
    event FundsReturned(address indexed participant, uint256 totalReceived);
    event AuctionConcluded(address indexed victor, uint256 finalOffer);
    event DeadlineExtended(uint256 newDeadline);

    constructor(
        address _premiumToken,
        string memory _auctionItem,
        uint256 _bidDuration
    ) {
        premiumToken = IERC20(_premiumToken);
        auctionCreator = msg.sender;
        auctionItem = _auctionItem;
        biddingDeadline = block.timestamp + _bidDuration;
    }

    function submitOffer(uint256 _offerValue) external nonReentrant {
        require(block.timestamp < biddingDeadline, "Bidding period concluded");
        require(_offerValue > topBidAmount, "Offer must surpass current best");
        require(
            premiumToken.transferFrom(msg.sender, address(this), _offerValue),
            "Token transfer unsuccessful"
        );

        if (currentLeader != address(0)) {
            // This calculate reimbursement (original bid + 10% of new offer)
            uint256 reimbursement = topBidAmount + (_offerValue / 10);
            claimableFunds[currentLeader] += reimbursement;
            
            // This deduct the incentive from the new offer
            _offerValue -= (_offerValue / 10);
            
            emit FundsReturned(currentLeader, reimbursement);
        }

        currentLeader = msg.sender;
        topBidAmount = _offerValue;
        
        emit NewLeaderDeclared(msg.sender, _offerValue);
    }

    function retrieveFunds() external nonReentrant {
        uint256 availableAmount = claimableFunds[msg.sender];
        require(availableAmount > 0, "No funds available for withdrawal");
        
        claimableFunds[msg.sender] = 0;
        require(premiumToken.transfer(msg.sender, availableAmount), "Transfer unsuccessful");
    }

    function finalizeAuction() external {
        require(msg.sender == auctionCreator, "Only creator can finalize");
        require(block.timestamp >= biddingDeadline, "Bidding still active");
        require(!isAuctionClosed, "Auction already finalized");

        isAuctionClosed = true;
        
        if (currentLeader != address(0)) {
            // Transfer the ACTUAL topBidAmount (already has 10% deducted)
            premiumToken.transfer(auctionCreator, topBidAmount);
        }
        
        emit AuctionConcluded(currentLeader, topBidAmount);
    }

    function prolongAuction(uint256 _extraTime) external {
        require(msg.sender == auctionCreator, "Only creator can extend");
        require(block.timestamp < biddingDeadline, "Bidding already concluded");
        
        biddingDeadline += _extraTime;
        emit DeadlineExtended(biddingDeadline);
    }

    // Read-only functions
    function checkClaimable(address _participant) external view returns (uint256) {
        return claimableFunds[_participant];
    }

    function remainingTime() external view returns (uint256) {
        if (block.timestamp >= biddingDeadline) return 0;
        return biddingDeadline - block.timestamp;
    }
}