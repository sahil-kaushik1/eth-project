// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * @title Degen Digit Hunt
 * @notice A daily digit guessing game powered by Pyth Entropy for ETHOnline 2025
 * @dev Players bet 0.001 ETH to guess a digit (0-9). Pyth Entropy provides verifiable randomness.
 *      All exact matches split the pot. If no winners, pot rolls over. 5% house fee on each pot.
 */

// Pyth Entropy interface for randomness
// import chainlink from chainlink
interface IEntropy {
    function request(
        address provider,
        bytes32 userCommitment,
        bool useBlockHash
    ) external payable returns (uint64 sequenceNumber);

    function reveal(
        address provider,
        uint64 sequenceNumber,
        bytes32 userRandomNumber,
        bytes32 providerRevelation
    ) external returns (bytes32 randomNumber);

    function getFee(address provider) external view returns (uint128 fee);
}

contract DegenDigitHunt {
    // Constants
    uint256 public constant BET_AMOUNT = 0.001 ether;
    uint256 public constant HOUSE_FEE_PERCENT = 5;
    address public constant PYTH_ENTROPY_SEPOLIA = 0x41c9e39574F40Ad34c79f1C99B66A45eFB830d4c; // Sepolia testnet
    address public constant DEFAULT_PROVIDER = 0x6CC14824Ea2918f5De5C2f75A9Da968ad4BD6344; // Default Pyth provider
    
    // State variables
    address public owner;
    uint256 public currentRound;
    uint256 public currentPot;
    uint256 public houseFees;
    
    // Round tracking
    struct Round {
        uint256 roundId;
        uint256 totalBets;
        uint256 potAmount;
        uint8 winningDigit;
        bool revealed;
        uint256 revealTime;
        address[] players;
        mapping(address => uint8) guesses;
        mapping(uint8 => uint256) digitCounts; // Count per digit (0-9)
        address[] winners;
        uint256 payoutPerWinner;
    }
    
    mapping(uint256 => Round) public rounds;
    
    // Pyth Entropy tracking
    uint64 public currentEntropySequence;
    bytes32 public userRandomCommitment;
    bytes32 public storedUserRandom;
    
    // Events
    event BetPlaced(
        uint256 indexed roundId,
        address indexed player,
        uint8 guess,
        uint256 betAmount,
        uint256 newPotTotal
    );
    
    event RoundRevealed(
        uint256 indexed roundId,
        uint8 winningDigit,
        uint256 potAmount,
        uint256 winnersCount,
        uint256 payoutPerWinner,
        bytes32 entropyUsed
    );
    
    event WinnerPaid(
        uint256 indexed roundId,
        address indexed winner,
        uint256 amount,
        uint8 guess
    );
    
    event RoundRolledOver(
        uint256 indexed oldRoundId,
        uint256 indexed newRoundId,
        uint256 rolledAmount
    );
    
    event HouseFeesWithdrawn(address indexed owner, uint256 amount);
    
    event EntropyRequested(uint256 indexed roundId, uint64 sequenceNumber, bytes32 commitment);
    
    // Modifiers
    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner");
        _;
    }
    
    modifier validDigit(uint8 digit) {
        require(digit <= 9, "Digit must be 0-9");
        _;
    }
    
    constructor() {
        owner = msg.sender;
        currentRound = 1;
        currentPot = 0;
    }
    
    /**
     * @notice Place a bet on a digit (0-9) for the current round
     * @param guess The digit to bet on (0-9)
     */
    function placeBet(uint8 guess) external payable validDigit(guess) {
        require(msg.value == BET_AMOUNT, "Must bet exactly 0.001 ETH");
        require(!rounds[currentRound].revealed, "Round already revealed");
        require(rounds[currentRound].guesses[msg.sender] == 0 && 
                !hasPlayerBet(currentRound, msg.sender), "Already bet this round");
        
        Round storage round = rounds[currentRound];
        
        // Initialize round if first bet
        if (round.roundId == 0) {
            round.roundId = currentRound;
        }
        
        // Record bet
        round.players.push(msg.sender);
        round.guesses[msg.sender] = guess;
        round.digitCounts[guess]++;
        round.totalBets++;
        
        // Add to pot (including any rolled over amount)
        currentPot += msg.value;
        round.potAmount = currentPot;
        
        emit BetPlaced(currentRound, msg.sender, guess, msg.value, currentPot);
    }
    
    /**
     * @notice Request randomness from Pyth Entropy (called before reveal)
     * @param userRandom Random bytes32 from user for commitment
     */
    function requestEntropy(bytes32 userRandom) external payable onlyOwner {
        require(!rounds[currentRound].revealed, "Round already revealed");
        require(rounds[currentRound].totalBets >= 2, "Need at least 2 bets");
        
        IEntropy entropy = IEntropy(PYTH_ENTROPY_SEPOLIA);
        uint128 fee = entropy.getFee(DEFAULT_PROVIDER);
        require(msg.value >= fee, "Insufficient fee for entropy");
        
        // Store user random for later reveal
        storedUserRandom = userRandom;
        userRandomCommitment = keccak256(abi.encodePacked(userRandom));
        
        // Request entropy
        currentEntropySequence = entropy.request{value: fee}(
            DEFAULT_PROVIDER,
            userRandomCommitment,
            true
        );
        
        emit EntropyRequested(currentRound, currentEntropySequence, userRandomCommitment);
    }
    
    /**
     * @notice Reveal the winning digit using Pyth Entropy randomness
     * @param providerRevelation The revelation from Pyth provider
     */
    function revealRound(bytes32 providerRevelation) external onlyOwner {
        require(!rounds[currentRound].revealed, "Round already revealed");
        require(rounds[currentRound].totalBets >= 2, "Need at least 2 bets");
        require(currentEntropySequence != 0, "Entropy not requested");
        
        Round storage round = rounds[currentRound];
        
        // Get random number from Pyth Entropy
        IEntropy entropy = IEntropy(PYTH_ENTROPY_SEPOLIA);
        bytes32 randomNumber = entropy.reveal(
            DEFAULT_PROVIDER,
            currentEntropySequence,
            storedUserRandom,
            providerRevelation
        );
        
        // Convert random number to digit (0-9)
        uint8 winningDigit = uint8(uint256(randomNumber) % 10);
        
        round.winningDigit = winningDigit;
        round.revealed = true;
        round.revealTime = block.timestamp;
        
        // Calculate house fee (5%)
        uint256 houseFee = (currentPot * HOUSE_FEE_PERCENT) / 100;
        houseFees += houseFee;
        uint256 prizePool = currentPot - houseFee;
        
        // Find winners
        for (uint256 i = 0; i < round.players.length; i++) {
            address player = round.players[i];
            if (round.guesses[player] == winningDigit) {
                round.winners.push(player);
            }
        }
        
        // Calculate payout
        if (round.winners.length > 0) {
            round.payoutPerWinner = prizePool / round.winners.length;
            
            emit RoundRevealed(
                currentRound,
                winningDigit,
                currentPot,
                round.winners.length,
                round.payoutPerWinner,
                randomNumber
            );
            
            // Auto-payout winners
            for (uint256 i = 0; i < round.winners.length; i++) {
                address winner = round.winners[i];
                uint256 payout = round.payoutPerWinner;
                
                (bool success, ) = winner.call{value: payout}("");
                require(success, "Payout failed");
                
                emit WinnerPaid(currentRound, winner, payout, round.guesses[winner]);
            }
            
            // Reset pot
            currentPot = 0;
        } else {
            // No winners - pot rolls over to next round
            emit RoundRevealed(
                currentRound,
                winningDigit,
                currentPot,
                0,
                0,
                randomNumber
            );
            
            // Pot stays in currentPot for next round
        }
        
        // Move to next round
        uint256 oldRound = currentRound;
        currentRound++;
        
        if (round.winners.length == 0) {
            emit RoundRolledOver(oldRound, currentRound, currentPot);
        }
        
        // Reset entropy tracking
        currentEntropySequence = 0;
        userRandomCommitment = bytes32(0);
        storedUserRandom = bytes32(0);
    }
    
    /**
     * @notice Simplified reveal for demo/testing (uses block hash instead of Pyth)
     * @dev For quick testing without Pyth integration
     */
    function revealRoundSimple() external onlyOwner {
        require(!rounds[currentRound].revealed, "Round already revealed");
        require(rounds[currentRound].totalBets >= 2, "Need at least 2 bets");
        
        Round storage round = rounds[currentRound];
        
        // Use blockhash for demo randomness
        bytes32 randomHash = keccak256(abi.encodePacked(
            blockhash(block.number - 1),
            block.timestamp,
            currentRound,
            round.totalBets
        ));
        
        uint8 winningDigit = uint8(uint256(randomHash) % 10);
        
        round.winningDigit = winningDigit;
        round.revealed = true;
        round.revealTime = block.timestamp;
        
        // Calculate house fee (5%)
        uint256 houseFee = (currentPot * HOUSE_FEE_PERCENT) / 100;
        houseFees += houseFee;
        uint256 prizePool = currentPot - houseFee;
        
        // Find winners
        for (uint256 i = 0; i < round.players.length; i++) {
            address player = round.players[i];
            if (round.guesses[player] == winningDigit) {
                round.winners.push(player);
            }
        }
        
        // Calculate payout
        if (round.winners.length > 0) {
            round.payoutPerWinner = prizePool / round.winners.length;
            
            emit RoundRevealed(
                currentRound,
                winningDigit,
                currentPot,
                round.winners.length,
                round.payoutPerWinner,
                randomHash
            );
            
            // Auto-payout winners
            for (uint256 i = 0; i < round.winners.length; i++) {
                address winner = round.winners[i];
                uint256 payout = round.payoutPerWinner;
                
                (bool success, ) = winner.call{value: payout}("");
                require(success, "Payout failed");
                
                emit WinnerPaid(currentRound, winner, payout, round.guesses[winner]);
            }
            
            // Reset pot
            currentPot = 0;
        } else {
            emit RoundRevealed(
                currentRound,
                winningDigit,
                currentPot,
                0,
                0,
                randomHash
            );
        }
        
        // Move to next round
        uint256 oldRound = currentRound;
        currentRound++;
        
        if (round.winners.length == 0) {
            emit RoundRolledOver(oldRound, currentRound, currentPot);
        }
    }
    
    /**
     * @notice Withdraw accumulated house fees
     */
    function withdrawHouseFees() external onlyOwner {
        uint256 amount = houseFees;
        require(amount > 0, "No fees to withdraw");
        
        houseFees = 0;
        
        (bool success, ) = owner.call{value: amount}("");
        require(success, "Withdrawal failed");
        
        emit HouseFeesWithdrawn(owner, amount);
    }
    
    /**
     * @notice Get round details
     */
    function getRoundInfo(uint256 roundId) external view returns (
        uint256 totalBets,
        uint256 potAmount,
        uint8 winningDigit,
        bool revealed,
        uint256 winnersCount,
        uint256 payoutPerWinner
    ) {
        Round storage round = rounds[roundId];
        return (
            round.totalBets,
            round.potAmount,
            round.winningDigit,
            round.revealed,
            round.winners.length,
            round.payoutPerWinner
        );
    }
    
    /**
     * @notice Get player's guess for a round
     */
    function getPlayerGuess(uint256 roundId, address player) external view returns (uint8) {
        return rounds[roundId].guesses[player];
    }
    
    /**
     * @notice Get count of bets on a specific digit for current round
     */
    function getDigitCount(uint8 digit) external view validDigit(digit) returns (uint256) {
        return rounds[currentRound].digitCounts[digit];
    }
    
    /**
     * @notice Get all players in a round
     */
    function getRoundPlayers(uint256 roundId) external view returns (address[] memory) {
        return rounds[roundId].players;
    }
    
    /**
     * @notice Get all winners in a round
     */
    function getRoundWinners(uint256 roundId) external view returns (address[] memory) {
        return rounds[roundId].winners;
    }
    
    /**
     * @notice Check if player has bet in a round
     */
    function hasPlayerBet(uint256 roundId, address player) internal view returns (bool) {
        address[] memory players = rounds[roundId].players;
        for (uint256 i = 0; i < players.length; i++) {
            if (players[i] == player) {
                return true;
            }
        }
        return false;
    }
    
    /**
     * @notice Get current round status
     */
    function getCurrentRoundStatus() external view returns (
        uint256 roundId,
        uint256 totalBets,
        uint256 potAmount,
        bool revealed
    ) {
        Round storage round = rounds[currentRound];
        return (
            currentRound,
            round.totalBets,
            currentPot,
            round.revealed
        );
    }
    
    // Receive function for any ETH sent directly
    receive() external payable {}
}
