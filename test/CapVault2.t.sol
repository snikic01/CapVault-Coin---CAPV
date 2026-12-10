// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultStressTest is Test {
    CapVault public vault;
    MockUSDC public usdc;

    address public alice = address(0x1);
    address public bob = address(0x2);

    function setUp() public {
        usdc = new MockUSDC();
        vault = new CapVault(address(usdc));

        usdc.mint(alice, 200_000 * 1e6);
        usdc.mint(bob, 200_000 * 1e6);

        vm.prank(alice);
        usdc.approve(address(vault), type(uint256).max);

        vm.prank(bob);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice BTC LEKCIJA: Zastita od "Dust" uplata i zaokruzivanja na 0
     */
    function testBtcDustAndRoundingProtection() public {
        vm.prank(alice);
        vault.buy(1);
        assertEq(vault.balanceOf(alice), 1e13);

        // Simuliramo ogroman rast cene trezora (10.000.000 USDC na 1.001 token)
        usdc.mint(address(vault), 10_000_000 * 1e6);

        // Sada 1 najmanja jedinica USDC-a ne moze da kupi ni 1 wei CAPV-a -> mora da revertuje
        vm.prank(bob);
        vm.expectRevert("Premali iznos za kupovinu");
        vault.buy(1);
    }

    /**
     * @notice ETH / DEFI LEKCIJA: Zastita od "Vault Inflation / Donation" napada
     */
    function testEthVaultInflationAttackResistance() public {
        address attacker = address(0x666);
        usdc.mint(attacker, 50_000 * 1e6);
        vm.prank(attacker);
        usdc.approve(address(vault), type(uint256).max);

        // Napadac kupuje 10 CAPV za 1 USDC i zatim "donira" 10.000 USDC direktno u trezor
        vm.startPrank(attacker);
        vault.buy(1 * 1e6);
        usdc.transfer(address(vault), 10_000 * 1e6);
        vm.stopPrank();

        // Bob sada ulazi sa 10.000 USDC
        vm.prank(bob);
        vault.buy(10_000 * 1e6);

        // Bob odmah radi redeem -> zadrzava svoj kapital (umanjen samo za 1% fee)
        uint256 bobUsdcBefore = usdc.balanceOf(bob);
        vm.prank(bob);
        vault.redeem(vault.balanceOf(bob));
        uint256 bobUsdcAfter = usdc.balanceOf(bob);

        assertGt(bobUsdcAfter - bobUsdcBefore, 9_800 * 1e6);
    }

    /**
     * @notice ETH / MEV LEKCIJA: Zastita od manipulacije nasumicnoscu (Commit-Reveal)
     */
    function testEthCommitRevealAntiManipulation() public {
        uint256 realSeed = 777;
        uint256 fakeSeed = 888;

        vault.commitEpochSeed(keccak256(abi.encodePacked(realSeed)));
        vm.warp(block.timestamp + 30 days);

        vm.expectRevert("Neispravan seed");
        vault.rollEpoch(fakeSeed);

        vault.rollEpoch(realSeed);
        assertEq(vault.currentEpoch(), 1);
    }

    /**
     * @notice SOLANA LEKCIJA: Visokofrekventni spam (100 korisnika) + masovni "Bank Run"
     */
    function testSolanaHighFrequencySpamAndBankRun() public {
        uint256 numUsers = 100;

        // 1. 100 korisnika u istom bloku kupuje po 500 USDC
        for (uint256 i = 1; i <= numUsers; i++) {
            address user = address(uint160(1000 + i));
            usdc.mint(user, 500 * 1e6);
            vm.startPrank(user);
            usdc.approve(address(vault), 500 * 1e6);
            vault.buy(500 * 1e6);
            vm.stopPrank();
        }

        // 2. Prvih 99 korisnika panicno prodaje sve odjednom
        for (uint256 i = 1; i < numUsers; i++) {
            address user = address(uint160(1000 + i));
            uint256 bal = vault.balanceOf(user);
            vm.prank(user);
            vault.redeem(bal);
        }

        // 3. 100-ti (poslednji) korisnik ostaje zasticen i dobija vise od pocetnog uloga
        address lastUser = address(uint160(1000 + numUsers));
        uint256 lastUserBal = vault.balanceOf(lastUser);
        uint256 usdcBefore = usdc.balanceOf(lastUser);

        vm.prank(lastUser);
        vault.redeem(lastUserBal);

        uint256 usdcReturned = usdc.balanceOf(lastUser) - usdcBefore;
        assertGt(usdcReturned, 500 * 1e6);
    }

    /**
     * @notice FUZZ TEST (256 nasumicnih scenarija): Dokazuje da trezor NIKADA ne postaje nesolventan
     */
    function testFuzzTreasurySolvencyInvariant(uint96 rawBuyAmount, uint96 rawYieldProfit) public {
        uint256 buyAmount = bound(uint256(rawBuyAmount), 1 * 1e6, 90_000 * 1e6);
        uint256 yieldProfit = bound(uint256(rawYieldProfit), 0, 50_000 * 1e6);

        usdc.mint(alice, buyAmount);
        vm.startPrank(alice);
        usdc.approve(address(vault), buyAmount);
        vault.buy(buyAmount);
        vm.stopPrank();

        if (yieldProfit > 0) {
            usdc.mint(address(vault), yieldProfit);
        }

        // INVARIJANTA: Ukupan USDC u trezoru UVEK mora biti >= glavnice
        assertGe(vault.totalTreasuryUsdc(), vault.principalVault());
    }
}
