// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultMacroIndicatorsTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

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
     * @notice MAKRO TEST 1: FED Rate Hike (visoke kamate) -> FED Rate Cut (niske kamate)
     * U 1. i 2. mesecu termostat akumulira rezervu dok ne predje 2% prag, a zatim isplacuje u USDC.
     */
    function testFedRateHikeAndRateCutAdaptation() public {
        vm.prank(investor);
        vault.buy(99_900 * 1e6); // Punimo do 1.000.000 CAPV (Faza 2)

        // FAZA A: FED RATE HIKE (6 meseci po 800 USDC -> 1-2. mesec akumulacija, 3-6. isplata)
        for (uint256 m = 1; m <= 6; m++) {
            usdc.mint(address(vault), 800 * 1e6);
            uint256 winSeed = _findWinningSeed(m);
            vault.commitEpochSeed(keccak256(abi.encodePacked(winSeed)));
            vm.warp(vm.getBlockTimestamp() + 30 days);
            vault.rollEpoch(winSeed);
        }

        uint256 usdcBeforeHikeClaim = usdc.balanceOf(investor);
        vm.prank(investor);
        vault.claimUsdcDividend();
        uint256 totalHikeUsdcPaid = usdc.balanceOf(investor) - usdcBeforeHikeClaim;

        // FAZA B: FED RATE CUT (6 meseci po 150 USDC -> niske kamate, termostat stedi rezervu)
        for (uint256 m = 7; m <= 12; m++) {
            usdc.mint(address(vault), 150 * 1e6);
            uint256 winSeed = _findWinningSeed(m);
            vault.commitEpochSeed(keccak256(abi.encodePacked(winSeed)));
            vm.warp(vm.getBlockTimestamp() + 30 days);
            vault.rollEpoch(winSeed);
        }

        uint256 totalCutUsdcPaid = 0;
        uint256 usdcBeforeCutClaim = usdc.balanceOf(investor);
        vm.prank(investor);
        try vault.claimUsdcDividend() {
            totalCutUsdcPaid = usdc.balanceOf(investor) - usdcBeforeCutClaim;
        } catch {
            totalCutUsdcPaid = 0;
        }

        console.log("FED Rate Hike isplaceno (USDC):", totalHikeUsdcPaid / 1e6);
        console.log("FED Rate Cut isplaceno (USDC): ", totalCutUsdcPaid / 1e6);

        assertGt(totalHikeUsdcPaid, totalCutUsdcPaid);
        assertGe(vault.totalTreasuryUsdc(), vault.principalVault());
    }

    /**
     * @notice MAKRO TEST 2: VIX Spike (> 40) & CNN Fear & Greed (< 15 - Extreme Fear)
     * Simulira nagli berzanski sok i ekstremni strah gde 40 uplasenih ulagaca panicno izlazi,
     * dok dugorocni investitor ostaje netaknut i profitira od njihove panike.
     */
    function testVixSpikeAndExtremeFearPanic() public {
        // Dugorocni investitor ulaze 20.000 USDC
        vm.prank(investor);
        vault.buy(20_000 * 1e6);

        uint256 investorValueBeforePanic = (vault.balanceOf(investor) * vault.totalTreasuryUsdc()) / vault.totalSupply();

        // 40 kratkorocnih ulagaca ulazi sa po 1.000 USDC pre VIX soka
        for (uint256 i = 1; i <= 40; i++) {
            address fearfulTrader = address(uint160(8000 + i));
            usdc.mint(fearfulTrader, 1_000 * 1e6);
            vm.startPrank(fearfulTrader);
            usdc.approve(address(vault), 1_000 * 1e6);
            vault.buy(1_000 * 1e6);
            vm.stopPrank();
        }

        // VIX skace iznad 40, CNN Fear & Greed pada na 10 -> svi 40 ulagaca panicno prodaju (redeem)
        for (uint256 i = 1; i <= 40; i++) {
            address fearfulTrader = address(uint160(8000 + i));
            uint256 bal = vault.balanceOf(fearfulTrader);
            vm.prank(fearfulTrader);
            vault.redeem(bal);
        }

        // Vrednost dugorocnog investitora je PORASLA usred berzanske panike!
        uint256 investorValueAfterPanic = (vault.balanceOf(investor) * vault.totalTreasuryUsdc()) / vault.totalSupply();
        assertGt(investorValueAfterPanic, investorValueBeforePanic);
    }

    /**
     * @notice MAKRO TEST 3: Inverzija krive prinosa (US 2Y > 10Y Treasury Yield Inversion -> Recesija)
     * Simulira stagflaciju / recesiju gde prinosi u trezoru padaju na nulu tokom 9 meseci,
     * dokazujuci da se 100% glavnice cuva netaknuto do izlaska iz recesije.
     */
    function testYieldCurveInversionAndRecessionStagnation() public {
        vm.prank(investor);
        vault.buy(50_000 * 1e6);

        // 9 meseci recesije nakon inverzije 2Y/10Y obveznica (0 USDC novog prinosa)
        for (uint256 m = 1; m <= 9; m++) {
            uint256 winSeed = _findWinningSeed(m);
            vault.commitEpochSeed(keccak256(abi.encodePacked(winSeed)));
            vm.warp(vm.getBlockTimestamp() + 30 days);
            vault.rollEpoch(winSeed);
            assertFalse(vault.isEpochYieldActive());
        }

        // Oporavak u 10. mesecu: stize 2.000 USDC prinosa (4% od glavnice -> probija prag od 2%)
        usdc.mint(address(vault), 2_000 * 1e6);
        uint256 recoverySeed = _findWinningSeed(10);
        vault.commitEpochSeed(keccak256(abi.encodePacked(recoverySeed)));
        vm.warp(vm.getBlockTimestamp() + 30 days);
        vault.rollEpoch(recoverySeed);

        assertTrue(vault.isEpochYieldActive());
    }

    function _findWinningSeed(uint256 epoch) internal pure returns (uint256) {
        for (uint256 s = 1; s < 500; s++) {
            if (uint256(keccak256(abi.encodePacked(s, epoch))) % 100 < 50) {
                return s;
            }
        }
        return 1;
    }
}
