/**
 * Degen Digit Hunt - Full Round Simulation Script
 * 
 * This script simulates a complete game round:
 * 1. Deploy contract (or connect to existing)
 * 2. Create 5 test accounts
 * 3. Each account places a bet with different guesses
 * 4. Reveal the winning digit
 * 5. Display results and payouts
 * 
 * Usage:
 *   node test-simulation.js <contract-address>
 * 
 * Or edit CONTRACT_ADDRESS below and run:
 *   node test-simulation.js
 */

const { ethers } = require('ethers');
require('dotenv').config();

// Configuration
const CONTRACT_ADDRESS = process.argv[2] || 'YOUR_CONTRACT_ADDRESS_HERE'; // Replace with deployed address
const RPC_URL = process.env.RPC_URL || 'http://127.0.0.1:8545'; // Local or Sepolia
const PRIVATE_KEY = process.env.DEPLOYER_PRIVATE_KEY;

// Contract ABI (minimal for testing)
const CONTRACT_ABI = [
    "function placeBet(uint8 guess) external payable",
    "function revealRoundSimple() external",
    "function getCurrentRoundStatus() external view returns (uint256 roundId, uint256 totalBets, uint256 potAmount, bool revealed)",
    "function getRoundInfo(uint256 roundId) external view returns (uint256 totalBets, uint256 potAmount, uint8 winningDigit, bool revealed, uint256 winnersCount, uint256 payoutPerWinner)",
    "function getRoundWinners(uint256 roundId) external view returns (address[] memory)",
    "function getPlayerGuess(uint256 roundId, address player) external view returns (uint8)",
    "function currentRound() external view returns (uint256)",
    "event BetPlaced(uint256 indexed roundId, address indexed player, uint8 guess, uint256 betAmount, uint256 newPotTotal)",
    "event RoundRevealed(uint256 indexed roundId, uint8 winningDigit, uint256 potAmount, uint256 winnersCount, uint256 payoutPerWinner, bytes32 entropyUsed)",
    "event WinnerPaid(uint256 indexed roundId, address indexed winner, uint256 amount, uint8 guess)"
];

const BET_AMOUNT = ethers.utils.parseEther('0.001');

// Test accounts (use pre-funded local accounts or create wallets)
const TEST_PRIVATE_KEYS = [
    '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80', // Account 0
    '0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d', // Account 1
    '0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a', // Account 2
    '0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6', // Account 3
    '0x47e179ec197488593b187f80a00eb0da91f1b9d0b13f8733639f19c30a34926a', // Account 4
];

async function main() {
    console.log('🎲 Degen Digit Hunt - Full Round Simulation\n');
    console.log('='.repeat(60));

    // Setup provider
    const provider = new ethers.providers.JsonRpcProvider(RPC_URL);
    
    // Setup owner wallet
    const ownerWallet = new ethers.Wallet(PRIVATE_KEY, provider);
    const contract = new ethers.Contract(CONTRACT_ADDRESS, CONTRACT_ABI, ownerWallet);

    // Get initial state
    console.log('\n📊 Initial State:');
    const initialStatus = await contract.getCurrentRoundStatus();
    console.log(`   Round: ${initialStatus.roundId}`);
    console.log(`   Total Bets: ${initialStatus.totalBets}`);
    console.log(`   Pot: ${ethers.utils.formatEther(initialStatus.potAmount)} ETH`);
    console.log(`   Revealed: ${initialStatus.revealed}`);

    const currentRound = initialStatus.roundId.toNumber();

    // Create test accounts and place bets
    console.log('\n🎯 Placing Bets:');
    console.log('-'.repeat(60));

    const testGuesses = [3, 7, 3, 5, 7]; // Multiple guesses on 3 and 7 for potential winners

    for (let i = 0; i < TEST_PRIVATE_KEYS.length; i++) {
        const wallet = new ethers.Wallet(TEST_PRIVATE_KEYS[i], provider);
        const contractWithPlayer = contract.connect(wallet);
        const guess = testGuesses[i];

        try {
            console.log(`\n   Player ${i + 1}: ${wallet.address.slice(0, 8)}...`);
            console.log(`   Guessing: ${guess}`);
            
            const tx = await contractWithPlayer.placeBet(guess, {
                value: BET_AMOUNT,
                gasLimit: 200000
            });
            
            console.log(`   TX: ${tx.hash}`);
            await tx.wait();
            console.log(`   ✅ Bet placed!`);

        } catch (error) {
            console.log(`   ❌ Error: ${error.message}`);
        }
    }

    // Wait a bit and check updated state
    console.log('\n⏳ Waiting for transactions to settle...');
    await new Promise(resolve => setTimeout(resolve, 2000));

    const midStatus = await contract.getCurrentRoundStatus();
    console.log('\n📊 After Betting:');
    console.log(`   Total Bets: ${midStatus.totalBets}`);
    console.log(`   Pot: ${ethers.utils.formatEther(midStatus.potAmount)} ETH`);

    // Reveal the round
    console.log('\n🎰 Revealing Winning Digit...');
    console.log('-'.repeat(60));

    try {
        const revealTx = await contract.revealRoundSimple({
            gasLimit: 500000
        });
        console.log(`   TX: ${revealTx.hash}`);
        const receipt = await revealTx.wait();
        console.log(`   ✅ Round revealed!`);

        // Parse events
        const revealEvent = receipt.events?.find(e => e.event === 'RoundRevealed');
        if (revealEvent) {
            console.log(`\n   Winning Digit: ${revealEvent.args.winningDigit}`);
            console.log(`   Winners Count: ${revealEvent.args.winnersCount}`);
            console.log(`   Payout per Winner: ${ethers.utils.formatEther(revealEvent.args.payoutPerWinner)} ETH`);
        }

    } catch (error) {
        console.log(`   ❌ Reveal Error: ${error.message}`);
    }

    // Get final results
    console.log('\n🏆 Final Results:');
    console.log('='.repeat(60));

    const roundInfo = await contract.getRoundInfo(currentRound);
    console.log(`   Winning Digit: ${roundInfo.winningDigit}`);
    console.log(`   Total Pot: ${ethers.utils.formatEther(roundInfo.potAmount)} ETH`);
    console.log(`   Winners: ${roundInfo.winnersCount}`);
    
    if (roundInfo.winnersCount > 0) {
        console.log(`   Payout per Winner: ${ethers.utils.formatEther(roundInfo.payoutPerWinner)} ETH`);
        
        const winners = await contract.getRoundWinners(currentRound);
        console.log('\n   Winner Details:');
        for (const winner of winners) {
            const guess = await contract.getPlayerGuess(currentRound, winner);
            console.log(`   - ${winner}: Guessed ${guess} ✅`);
        }
    } else {
        console.log(`   💰 No winners! Pot rolls over to next round.`);
    }

    // Show all player guesses
    console.log('\n📋 All Player Guesses:');
    for (let i = 0; i < TEST_PRIVATE_KEYS.length; i++) {
        const wallet = new ethers.Wallet(TEST_PRIVATE_KEYS[i], provider);
        const guess = await contract.getPlayerGuess(currentRound, wallet.address);
        const isWinner = roundInfo.winningDigit == guess && guess > 0;
        console.log(`   Player ${i + 1}: Guessed ${testGuesses[i]} ${isWinner ? '🎉 WINNER!' : '❌'}`);
    }

    console.log('\n' + '='.repeat(60));
    console.log('✅ Simulation Complete!');
    console.log('='.repeat(60));
}

// Run simulation
main()
    .then(() => process.exit(0))
    .catch((error) => {
        console.error('\n❌ Simulation Failed:');
        console.error(error);
        process.exit(1);
    });
