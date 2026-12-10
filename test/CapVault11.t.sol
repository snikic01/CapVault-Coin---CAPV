// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import {Test, console} from "forge-std/Test.sol";
import {CapVault} from "../src/CapVault.sol";
import {MockUSDC} from "./CapVault.t.sol";

contract CapVaultCreatorAllocationImpactTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public creator = address(this);
    address public investor = address(0xA11CE);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(investor, 200_000 * 1e6);
        vm.prank(investor);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice SCENARIO 1: Osnivac odmah prodaje (redeem) svih svojih 1.000 CAPV cim udje prvi investitor
     * Dokazuje da je uticaj na kapital prvog investitora zanemarljiv (< 1%) i da nema "rug-pull" efekta.
     */
    function testCreatorImmediateDumpImpactOnEarlyInvestors() public {
        // Investitor ulaze 10.000 USDC -> dobija 100.000 CAPV (ukupno u opticaju 101.000 CAPV)
        vm.prank(investor);
        vault.buy(10_000 * 1e6);

        // Osnivac odmah radi redeem svih 1.000 CAPV
        uint256 creatorUsdcBefore = usdc.balanceOf(creator);
        vault.redeem(1_000 * 1e18);
        uint256 creatorExtractedUsdc = usdc.balanceOf(creator) - creatorUsdcBefore;

        // Investitor odmah posle toga izlazi da proveri koliko mu je kapitala ostalo
        uint256 investorUsdcBefore = usdc.balanceOf(investor);
        vm.prank(investor);
        vault.redeem(100_000 * 1e18);
        uint256 investorRecoveredUsdc = usdc.balanceOf(investor) - investorUsdcBefore;

        console.log("Osnivac izvukao odmah (USDC):   ", creatorExtractedUsdc / 1e6);
        console.log("Investitor povratio posle (USDC):", investorRecoveredUsdc / 1e6);

        // Osnivac izvlaci ~98 USDC (< 1%), a investitor zadrzava preko 9.800 USDC (umanjeno samo za svoj 1% fee)
        assertLt(creatorExtractedUsdc, 100 * 1e6);
        assertGt(investorRecoveredUsdc, 9_800 * 1e6);
    }

    /**
     * @notice SCENARIO 2: Osnivac drzi svojih 1.000 CAPV dugorocno (Diamond Hands)
     * Dokazuje da u Fazi 2 osnivac dobija tacno 0.1% od svake isplacene USDC dividende.
     */
    function testCreatorDiamondHandsPassiveIncomeInPhase2() public {
        // Investitor popunjava preostalih 999.000 CAPV do limita od 1.000.000 CAPV
        vm.prank(investor);
        vault.buy(99_900 * 1e6);

        assertEq(vault.totalSupply(), vault.MAX_SUPPLY());
        // Osnivac drzi tacno 0.1% (1.000 / 1.000.000)
        assertEq((vault.balanceOf(creator) * 10_000) / vault.totalSupply(), 10); // 10 bps = 0.10%

        // Trezor zaradjuje 20.000 USDC profita -> 50% (10.000 USDC) se deli u dobitnoj epohi
        usdc.mint(address(vault), 20_000 * 1e6);

        uint256 winSeed = 0;
        for (uint256 s = 1; s < 100; s++) {
            if (uint256(keccak256(abi.encodePacked(s, uint256(1)))) % 100 < 50) {
                winSeed = s;
                break;
            }
        }

        vault.commitEpochSeed(keccak256(abi.encodePacked(winSeed)));
        vm.warp(vm.getBlockTimestamp() + 30 days);
        vault.rollEpoch(winSeed);

        // Osnivac preuzima svoju dividendu (0.1% od 10.000 USDC = tacno 10 USDC)
        uint256 creatorUsdcBefore = usdc.balanceOf(creator);
        vault.claimUsdcDividend();
        uint256 creatorDividend = usdc.balanceOf(creator) - creatorUsdcBefore;

        console.log("Dividenda osnivaca od 10.000 USDC raspodele (USDC):", creatorDividend / 1e6);
        assertEq(creatorDividend, 10 * 1e6); // Tacno 10.00 USDC!
    }
}
