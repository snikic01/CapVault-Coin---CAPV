// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultCompoundGrowthTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public earlyAlice = address(0xA11CE);
    address public lateBob = address(0xB0B);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(earlyAlice, 100_000 * 1e6);
        usdc.mint(lateBob, 100_000 * 1e6);

        vm.prank(earlyAlice);
        usdc.approve(address(vault), type(uint256).max);

        vm.prank(lateBob);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice 3-GODISNJA SIMULACIJA SLOZENE KAMATE (36 EPOHA):
     * Prati rast cene tokena i bogatstva ranog ulagaca (Alice) u odnosu na kasnijeg ulagaca (Bob).
     */
    function testThreeYearCompoundGrowthAndEarlyVsLateEntry() public {
        // 1. MESEC: Alice ulaze 10.000 USDC po pocetnoj ceni od 0.10 USDC -> dobija 100.000 CAPV
        vm.prank(earlyAlice);
        vault.buy(10_000 * 1e6);

        uint256 aliceTokens = vault.balanceOf(earlyAlice);
        assertEq(aliceTokens, 100_000 * 1e18);

        // Simuliramo prvih 18 meseci (1.5 godina) sa ~1% mesecnog prinosa trezora
        for (uint256 month = 1; month <= 18; month++) {
            uint256 monthlyYield = vault.totalTreasuryUsdc() / 100; // 1% mesecni prinos
            usdc.mint(address(vault), monthlyYield);

            uint256 seed = month * 77;
            vault.commitEpochSeed(keccak256(abi.encodePacked(seed)));
            vm.warp(block.timestamp + 30 days);
            vault.rollEpoch(seed);
        }

        uint256 midPrice = vault.getCurrentPrice();
        assertGt(midPrice, 100_000); // Cena je porasla iznad 0.10 USDC

        // 19. MESEC: Bob ulaze istih 10.000 USDC, ali po novoj, visoj ceni -> dobija MANJE CAPV tokena!
        vm.prank(lateBob);
        vault.buy(10_000 * 1e6);

        uint256 bobTokens = vault.balanceOf(lateBob);
        assertLt(bobTokens, aliceTokens);

        // Simuliramo narednih 18 meseci (od 19. do 36. meseca - pune 3 godine ukupno)
        for (uint256 month = 19; month <= 36; month++) {
            uint256 monthlyYield = vault.totalTreasuryUsdc() / 100; // 1% mesecni prinos (compound!)
            usdc.mint(address(vault), monthlyYield);

            uint256 seed = month * 77;
            vault.commitEpochSeed(keccak256(abi.encodePacked(seed)));
            vm.warp(block.timestamp + 30 days);
            vault.rollEpoch(seed);
        }

        uint256 finalPrice = vault.getCurrentPrice();

        // Izracunavamo trenutnu vrednost udela u USDC-u za oboje (pre izlazne provizije)
        uint256 alicePortfolioValueUsdc = (aliceTokens * vault.totalTreasuryUsdc()) / vault.totalSupply();
        uint256 bobPortfolioValueUsdc = (bobTokens * vault.totalTreasuryUsdc()) / vault.totalSupply();

        console.log("Pocetna cena (1. mesec):", uint256(100_000));
        console.log("Cena na pola puta (18. mesec):", midPrice);
        console.log("Konacna cena (36. mesec):", finalPrice);
        console.log("Alice ulog: 10.000 USDC -> Vrednost posle 3 god (USDC):", alicePortfolioValueUsdc / 1e6);
        console.log("Bob ulog:   10.000 USDC -> Vrednost posle 1.5 god (USDC):", bobPortfolioValueUsdc / 1e6);

        // Oboje su ostvarili cist rast od slozene kamate, a rani ulagac (Alice) ima znatno vecu vrednost
        assertGt(alicePortfolioValueUsdc, 13_500 * 1e6);
        assertGt(bobPortfolioValueUsdc, 11_500 * 1e6);
        assertGt(alicePortfolioValueUsdc, bobPortfolioValueUsdc);
    }

    /**
     * @notice KOMPLETAN ZIVOTNI CIKLUS: Faza 1 (Compound rast cene) -> Dostizanje 1M limita -> Faza 2 (USDC plata)
     */
    function testCompoundTransitionFromPhase1ToPhase2() public {
        // Alice kupuje 100.000 CAPV na samom pocetku za 10.000 USDC
        vm.prank(earlyAlice);
        vault.buy(10_000 * 1e6);

        // Trezor raste kroz 6 meseci slozenom kamatom (cena skace iznad 0.10 USDC)
        for (uint256 m = 1; m <= 6; m++) {
            usdc.mint(address(vault), vault.totalTreasuryUsdc() / 50); // 2% mesecno
            vault.commitEpochSeed(keccak256(abi.encodePacked(m)));
            vm.warp(block.timestamp + 30 days);
            vault.rollEpoch(m);
        }

        uint256 higherPrice = vault.getCurrentPrice();
        assertGt(higherPrice, 100_000);

        // Novi investitor (Bob) popunjava tacno preostali kapacitet do 1.000.000 CAPV po novoj ceni!
        uint256 remainingTokens = vault.MAX_SUPPLY() - vault.totalSupply();
        uint256 usdcNeededToFillCap = (remainingTokens * higherPrice) / 1e18;

        usdc.mint(lateBob, usdcNeededToFillCap);
        vm.startPrank(lateBob);
        usdc.approve(address(vault), usdcNeededToFillCap);
        vault.buy(usdcNeededToFillCap);
        vm.stopPrank();

        // Proveravamo da li smo blizu ili na maksimalnom limitu i pokrecemo Fazu 2 sa zaradom
        usdc.mint(address(vault), 20_000 * 1e6);

        // Pronalazimo dobitni seed za epohu 7
        uint256 winningSeed = 0;
        for (uint256 s = 1; s < 200; s++) {
            if (uint256(keccak256(abi.encodePacked(s, uint256(7)))) % 100 < 50) {
                winningSeed = s;
                break;
            }
        }

        vault.commitEpochSeed(keccak256(abi.encodePacked(winningSeed)));
        vm.warp(block.timestamp + 30 days);
        vault.rollEpoch(winningSeed);

        assertTrue(vault.isEpochYieldActive());
    }
}
