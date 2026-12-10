// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultExitFeeSnowballTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public diamondHandsAlice = address(0xA11CE);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(diamondHandsAlice, 100_000 * 1e6);
        vm.prank(diamondHandsAlice);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice EFEKAT GRUDVE SNEGA (Diamond Hands vs. Paper Hands):
     * Alice drzi tokene na duze staze, dok 15 kratkorocnih trgovaca ulazi i izlazi.
     * Svaki njihov izlazak ostavlja 1% u trezoru i direktno bogati Alice.
     */
    function testDiamondHandsSnowballEffect() public {
        // 1. Alice ulaze 10.000 USDC na pocetku (dobija 100.000 CAPV po ceni 0.10 USDC)
        vm.prank(diamondHandsAlice);
        vault.buy(10_000 * 1e6);

        uint256 initialPrice = vault.getCurrentPrice();
        assertEq(initialPrice, 100_000); // 0.10 USDC

        // 2. 15 nestrpljivih trgovaca ulazi sa po 10.000 USDC i odmah izlazi (redeem)
        for (uint256 i = 1; i <= 15; i++) {
            address paperHandsTrader = address(uint160(5000 + i));
            usdc.mint(paperHandsTrader, 10_000 * 1e6);

            vm.startPrank(paperHandsTrader);
            usdc.approve(address(vault), 10_000 * 1e6);
            vault.buy(10_000 * 1e6);

            uint256 traderTokens = vault.balanceOf(paperHandsTrader);
            vault.redeem(traderTokens);
            vm.stopPrank();
        }

        // 3. Cena jednog CAPV tokena je sada porasla iskljucivo od tudjih 1% izlaznih provizija!
        uint256 priceAfterExits = vault.getCurrentPrice();
        assertGt(priceAfterExits, initialPrice);

        // 4. Alice sada odlucuje da izadje -> cak i kad plati svoj 1% fee, dobija VISE nego sto je ulozila!
        uint256 aliceUsdcBefore = usdc.balanceOf(diamondHandsAlice);
        uint256 aliceTokens = vault.balanceOf(diamondHandsAlice);

        vm.prank(diamondHandsAlice);
        vault.redeem(aliceTokens);

        uint256 aliceFinalUsdc = usdc.balanceOf(diamondHandsAlice) - aliceUsdcBefore;
        // Ulozila je 10.000 USDC, a izvlaci preko 11.200 USDC cistog profita od provizija!
        assertGt(aliceFinalUsdc, 11_200 * 1e6);
    }

    /**
     * @notice PROVIZIJE OTKLJUCAVAJU TERMOSTAT:
     * Dokazuje da novac koji ostaje od izlaznih provizija ulazi u getLiquidBuffer()
     * i sam otkljucava isplatu kamate u narednoj epohi bez ikakvog spoljnog prinosa.
     */
    /**
     * @notice SINERGIJA PROVIZIJA I PRINOSA OTKLJUCAVA TERMOSTAT:
     * Sam prinos od 50 USDC na 10.000 USDC glavnice (0.5%) ne bi bio dovoljan za prag od 2%,
     * ali zajedno sa izlaznim provizijama kratkorocnih trgovaca probija prag od 2% i otkljucava kamatu!
     */
    function testExitFeesTriggerThermostatYield() public {
        // Alice ulaze 10.000 USDC
        vm.prank(diamondHandsAlice);
        vault.buy(10_000 * 1e6);

        // 5 kratkorocnih trgovaca ulazi i izlazi -> ostavljaju ~196 USDC u provizijama
        for (uint256 i = 1; i <= 5; i++) {
            address trader = address(uint160(6000 + i));
            usdc.mint(trader, 10_000 * 1e6);
            vm.startPrank(trader);
            usdc.approve(address(vault), 10_000 * 1e6);
            vault.buy(10_000 * 1e6);
            vault.redeem(vault.balanceOf(trader));
            vm.stopPrank();
        }

        // Trezor dodaje samo 50 USDC prinosa (0.5%), sto zajedno sa provizijama prelazi prag od 2%
        usdc.mint(address(vault), 50 * 1e6);

        uint256 buffer = vault.getLiquidBuffer();
        assertGt(buffer, (vault.principalVault() * 200) / 10_000);

        // Pronalazimo dobitni seed za epohu 1
        uint256 winningSeed = 0;
        for (uint256 s = 1; s < 100; s++) {
            if (uint256(keccak256(abi.encodePacked(s, uint256(1)))) % 100 < 50) {
                winningSeed = s;
                break;
            }
        }

        vault.commitEpochSeed(keccak256(abi.encodePacked(winningSeed)));
        vm.warp(block.timestamp + 30 days);
        vault.rollEpoch(winningSeed);

        // Termostat je sada ZELEN i otkljucao je kamatu!
        assertTrue(vault.isEpochYieldActive());
    }
}
