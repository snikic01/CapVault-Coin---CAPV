// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultBlackSwanTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public alice = address(0x1);
    address public bob = address(0x2);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(alice, 200_000 * 1e6);
        usdc.mint(bob, 200_000 * 1e6);

        vm.prank(alice);
        usdc.approve(address(vault), type(uint256).max);

        vm.prank(bob);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice KRIPTOGRAFSKI NAPAD: Zastita od Replay napada i neovlascenog menjanja seed-a
     */
    function testCryptographicReplayAndAccessAttack() public {
        uint256 secretSeed = 999999;
        bytes32 seedHash = keccak256(abi.encodePacked(secretSeed));

        // 1. Nepoznati AI bot pokusava da podmetne svoj seed -> mora da padne
        vm.prank(address(0xBAD));
        vm.expectRevert();
        vault.commitEpochSeed(seedHash);

        // 2. Vlasnik regularno zakljucava i otvara 1. epohu
        vault.commitEpochSeed(seedHash);
        vm.warp(block.timestamp + 30 days);
        vault.rollEpoch(secretSeed);
        assertEq(vault.currentEpoch(), 1);

        // 3. Bot presrece secretSeed iz 1. epohe i pokusava Replay napad u 2. epohi -> mora da padne
        vm.warp(block.timestamp + 30 days);
        vm.expectRevert("Seed nije unapred zakljucan");
        vault.rollEpoch(secretSeed);
    }

    /**
     * @notice AI BOT EXPLOIT: Pokusaj duplog preuzimanja USDC dividende prebacivanjem tokena na drugi novcanik
     */
    function testDoubleClaimDividendTransferExploit() public {
        // Punimo ugovor do 1.000.000 CAPV (Faza 2)
        vm.prank(alice);
        vault.buy(99_900 * 1e6);

        // Dodajemo 10.000 USDC profita
        usdc.mint(address(vault), 10_000 * 1e6);

        // Pronalazimo dobitni seed za epohu 1
        uint256 winningSeed = 0;
        for (uint256 i = 1; i < 100; i++) {
            if (uint256(keccak256(abi.encodePacked(i, uint256(1)))) % 100 < 50) {
                winningSeed = i;
                break;
            }
        }

        vault.commitEpochSeed(keccak256(abi.encodePacked(winningSeed)));
        vm.warp(block.timestamp + 30 days);
        vault.rollEpoch(winningSeed);

        // Alice preuzima svoju dividendu
        vm.prank(alice);
        vault.claimUsdcDividend();

        // Alice odmah prebacuje sve svoje tokene na drugi novcanik (Bob) i pokusava ponovo da naplati istu epohu
        uint256 aliceTokens = vault.balanceOf(alice);
        vm.prank(alice);
        vault.transfer(bob, aliceTokens);

        vm.prank(bob);
        vm.expectRevert("Nema dostupne USDC dividende za preuzimanje");
        vault.claimUsdcDividend();
    }

    /**
     * @notice BLACK SWAN MARKET CRASH: 12 meseci 0% kamate + masovna panika
     */
    function testBlackSwanMarketCrashZeroYield() public {
        vm.prank(alice);
        vault.buy(50_000 * 1e6);

        // 12 uzastopnih meseci trziste je u kolapsu (0 USDC novog profita u trezoru)
        for (uint256 month = 1; month <= 12; month++) {
            vault.commitEpochSeed(keccak256(abi.encodePacked(month)));
            vm.warp(block.timestamp + 30 days);
            vault.rollEpoch(month);

            // Termostat mora da drzi kamatu na FALSE svih 12 meseci jer nema viska rezerve
            assertFalse(vault.isEpochYieldActive());
        }

        // Glavnica ostaje 100% netaknuta i Alice moze da povuce svoj novac
        assertEq(vault.totalTreasuryUsdc(), 50_000 * 1e6);
    }
}
