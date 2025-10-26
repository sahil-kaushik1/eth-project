//SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./DeployHelpers.s.sol";
import { DegenDigitHunt } from "../contracts/DegenDigitHunt.sol";

/**
 * @notice Deployment script for DegenDigitHunt contract
 * @dev Run with: yarn deploy
 */
contract DeployDegenDigitHunt is ScaffoldETHDeploy {
    function run() external returns (DegenDigitHunt) {
        uint256 deployerPrivateKey = setupLocalhostEnv();
        
        if (deployerPrivateKey == 0) {
            revert("DEPLOYER_PRIVATE_KEY not set");
        }

        vm.startBroadcast(deployerPrivateKey);
        
        DegenDigitHunt game = new DegenDigitHunt();
        
        console.logString(
            string.concat(
                "DegenDigitHunt deployed at: ", vm.toString(address(game))
            )
        );
        
        vm.stopBroadcast();

        /**
         * This function generates the file containing the contracts Abi definitions.
         * These definitions are used to derive the types needed in the custom scaffold-eth hooks, for example.
         * This function should be called last.
         */
        exportDeployments();
        
        return game;
    }
}
