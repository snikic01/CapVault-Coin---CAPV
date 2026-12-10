// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultEdgeCasesTest is Test {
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

        usdc.mint(alice, 500_000 * 1e6);
        usdc.mint(bob, 500_000 * 1e6);

        vm.prank(alice);
        usdc.approve(address(vault), type(uint256).max);

        vm.prank(bob);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice TOTALNI IZLAZAK (totalSupply == 0) I PONOVNO POKRETANJE TREZORA
     * Proverava sta se desava kada bukvalno SVI (ukljucujuci kreatora) urade redeem()
     */
    function testTotalDrainAndTreasuryRestart() public {
        // Alice kupuje 9.000 CAPV za 900 USDC (ukupno sa kreatorovih 1.000 = 10.000 CAPV)
        vm.prank(alice);
        vault.buy(900 * 1e6);

        // Alice izlazi
        uint256 aliceBal = vault.balanceOf(alice);
        vm.prank(alice);
        vault.redeem(aliceBal);

        // Kreator izlazi (poslednji korisnik) -> totalSupply postaje 0!
        uint256 creatorBal = vault.balanceOf(address(this));
        vault.redeem(creatorBal);

        assertEq(vault.totalSupply(), 0);
        // U trezoru je ostao onaj poslednji 1% izlazne provizije
        uint256 leftoverDust = vault.totalTreasuryUsdc();
        assertGt(leftoverDust, 0);

        // Cena se bezbedno resetuje na 0.10 USDC bez deljenja sa nulom (Division by Zero)
        assertEq(vault.getCurrentPrice(), 100_000);

        // Bob dolazi kao novi kupac i ponovo pokrece trezor
        vm.prank(bob);
        vault.buy(100 * 1e6);

        assertEq(vault.balanceOf(bob), 1_000 * 1e18);
        assertGt(vault.getCurrentPrice(), 100_000); // Bob odmah profitira od preostalog 1%
    }

    /**
     * @notice VIŠESTRUKE EPOHE (Multi-Epoch Accumulation)
     * Korisnik ne preuzima dividendu 6 meseci zaredom, pa povlaci sve odjednom
     */
    function testMultiEpochDividendAccumulation() public {
        // Punimo do 1.000.000 CAPV (Faza 2)
        vm.prank(alice);
        vault.buy(99_900 * 1e6);

        uint256 totalExpectedAliceReward = 0;

        // Prolazimo kroz 6 uzastopnih epoha sa zaradom u trezoru
        for (uint256 epoch = 1; epoch <= 6; epoch++) {
            // Trezor svakog meseca zaradi 4.000 USDC
            usdc.mint(address(vault), 4_000 * 1e6);

            // Pronalazimo dobitni seed za tu epohu
            uint256 winningSeed = 0;
            for (uint256 i = 1; i < 200; i++) {
                if (uint256(keccak256(abi.encodePacked(i, epoch))) % 100 < 50) {
                    winningSeed = i;
                    break;
                }
            }

            uint256 bufferBefore = vault.getLiquidBuffer();
            uint256 yieldDistributed = bufferBefore / 2;
            // Alice drzi 99.9% (999.000 od 1.000.000 CAPV)
            totalExpectedAliceReward += (yieldDistributed * 999) / 1000;

            vault.commitEpochSeed(keccak256(abi.encodePacked(winningSeed)));
            vm.warp(block.timestamp + 30 days);
            vault.rollEpoch(winningSeed);
        }

        // Tek nakon 6 meseci Alice prvi put klikce claimUsdcDividend()
        uint256 aliceUsdcBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        vault.claimUsdcDividend();
        uint256 aliceClaimed = usdc.balanceOf(alice) - aliceUsdcBefore;

        assertApproxEqAbs(aliceClaimed, totalExpectedAliceReward, 1e6);
    }

    /**
     * @notice TIMING & ACCESS GUARD: Pokusaj preranog pokretanja epohe (1 sekundu pre isteka 30 dana)
     */
    function testCannotRollEpochOneSecondEarly() public {
        uint256 seed = 12345;
        vault.commitEpochSeed(keccak256(abi.encodePacked(seed)));

        // Pomeramo vreme za 30 dana MINUS 1 sekunda
        vm.warp(block.timestamp + 30 days - 1);

        vm.expectRevert("Tekuca epoha jos traje");
        vault.rollEpoch(seed);

        // Pomeramo za tu poslednju 1 sekundu -> sada prolazi
        vm.warp(block.timestamp + 1);
        vault.rollEpoch(seed);
        assertEq(vault.currentEpoch(), 1);
    }
}
