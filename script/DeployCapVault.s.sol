// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {CapVault} from "../src/CapVault.sol";

/**
 * @title DeployCapVault
 * @notice Deployment skripta za CapVault (CAPV) sa Aave V3 Yield Adapter-om
 *         na Base Sepolia Testnet (Chain ID: 84532) ili Base Mainnet (Chain ID: 8453).
 */
contract DeployCapVault is Script {
    // =========================================================================
    // BASE MAINNET (Chain ID: 8453) - Zvanicne Circle & Aave V3 adrese
    // =========================================================================
    address public constant BASE_MAINNET_USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address public constant BASE_MAINNET_AAVE_POOL = 0xA238Dd80C259a72e81d7e4664a9801593F98d1c5;
    address public constant BASE_MAINNET_AUSDC = 0x4e65fE4DbA92790696d040ac24Aa414708F5c0AB;

    // =========================================================================
    // BASE SEPOLIA TESTNET (Chain ID: 84532) - Zvanicne Aave V3 Testnet adrese
    // =========================================================================
    address public constant BASE_SEPOLIA_USDC = 0xba50Cd2A20f6DA35D788639E581bca8d0B5d4D5f;
    address public constant BASE_SEPOLIA_AAVE_POOL = 0x8bAB6d1b75f19e9eD9fCe8b9BD338844fF79aE27;
    address public constant BASE_SEPOLIA_AUSDC = 0x10F1A9D11CDf50041f3f8cB7191CBE2f31750ACC;

    function run() external returns (CapVault) {
        bool isMainnet = block.chainid == 8453;

        address defaultUsdc = isMainnet ? BASE_MAINNET_USDC : BASE_SEPOLIA_USDC;
        address defaultPool = isMainnet ? BASE_MAINNET_AAVE_POOL : BASE_SEPOLIA_AAVE_POOL;
        address defaultAUsdc = isMainnet ? BASE_MAINNET_AUSDC : BASE_SEPOLIA_AUSDC;

        address usdc = vm.envOr("USDC_ADDRESS", defaultUsdc);
        address aavePool = vm.envOr("AAVE_POOL_ADDRESS", defaultPool);
        address aUsdc = vm.envOr("AUSDC_ADDRESS", defaultAUsdc);

        vm.startBroadcast();

        CapVault vault = new CapVault(usdc, aavePool, aUsdc);

        vm.stopBroadcast();

        console.log("=== CapVault (CAPV) + Aave V3 Deployment Summary ===");
        console.log("Contract Address:", address(vault));
        console.log("Network Chain ID:", block.chainid);
        console.log("Connected USDC:  ", usdc);
        console.log("Aave V3 Pool:    ", aavePool);
        console.log("Aave aUSDC:      ", aUsdc);

        return vault;
    }
}
