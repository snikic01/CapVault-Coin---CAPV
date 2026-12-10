# CapVault (`CAPV`)

> **Decentralized, Liquidity-Gated Treasury Protocol with Hard-Capped Supply, Autonomous Aave V3 Yield, and Stochastic Yield Epochs.**

[![License: MIT](https://shields.io)](https://opensource.org)
[![Solidity](https://shields.io^0.8.20-363636.svg)](https://soliditylang.org)
[![Foundry](https://shields.io)](https://getfoundry.sh)
[![Network: Base Sepolia](https://shields.io)](https://basescan.org)

**CapVault (`CAPV`)** is an open-source, non-custodial, and unstoppable DeFi vault protocol designed to combine strict supply scarcity (`1,000,000 CAPV` hard cap) with 100% USDC treasury backing, autonomous **Aave V3** yield generation, guaranteed redemption floor protection, and a self-regulating yield distribution engine.

---

## Live Deployments

* **Base Sepolia Testnet (`Chain ID: 84532`):**
  * **CapVault (`CAPV`) Contract:** `0x186fA03341a653254C774F15386dAfE55fDf0AC1`
  * **Connected Aave V3 Pool:** `0x8bAB6d1b75f19e9eD9fCe8b9BD338844fF79aE27`
  * **Connected Testnet USDC:** `0xba50Cd2A20f6DA35D788639E581bca8d0B5d4D5f`

---

## Core Architecture & Mechanics

1. **Hard-Capped & Divisible Supply (`1,000,000 CAPV`)**
   * Standard ERC-20 token with **18 decimals** (divisible down to 10⁻¹⁸, similar to Satoshis in Bitcoin).
   * Maximum total supply is strictly capped at `1,000,000 CAPV` (`MAX_SUPPLY`), including a transparent `1,000 CAPV` (0.1%) creator allocation at deployment.
   * Starting mint price is anchored at **`0.10 USDC`** per `CAPV` and scales dynamically with treasury growth.

2. **Autonomous Aave V3 Yield Adapter & 100% Treasury Backing**
   * Incoming `USDC` deposits are immediately supplied to the **Aave V3** lending pool (`aBasUSDC`), generating continuous market yield autonomously with zero idle capital and zero manual intervention.
   * Token holders can burn their `CAPV` at any second via `redeem()` ("a-vista" liquidity) to claim their proportional share of the underlying treasury (minus a 1% redemption fee retained in the vault to benefit remaining long-term holders).

3. **Liquidity-Gated "Thermostat" (Yield & Principal Safety)**
   * Before any yield is distributed, the protocol checks the **Liquid Buffer** (excess reserves above core principal and unclaimed dividends).
   * If the reserve buffer falls below the safety threshold (`2%` above principal), yield distribution is automatically paused (`0%`) to preserve 100% of user principal across all macroeconomic regimes.

4. **Stochastic Epochs, Unstoppable Fallback & Two-Phase Distribution**
   * Time operates in 30-day epochs (`EPOCH_DURATION`) protected by a *Commit-Reveal* scheme (`commitEpochSeed` / `rollEpoch`).
   * **Unstoppable Fallback:** If the owner ever loses access to their key or delays beyond a 7-day `GRACE_PERIOD` (`37 days` total), any participant can trigger `fallbackRollEpoch()` so the protocol runs indefinitely.
   * **Phase 1 (`totalSupply < 1,000,000 CAPV`):** Active yield compounds directly into the vault, increasing the backing value per `CAPV`.
   * **Phase 2 (`totalSupply == 1,000,000 CAPV`):** Primary minting permanently closes, and all future active epoch yields are distributed directly in **pure `USDC`** via `claimUsdcDividend()`.

---

## Protocol Parameters

| Parameter | Value | Description |
| :--- | :--- | :--- |
| **Token Name / Symbol** | `CapVault` / `CAPV` | ERC-20 standard token |
| **Decimals** | `18` | Full fractional divisibility |
| **Max Supply** | `1,000,000 CAPV` | Immutable hard cap |
| **Initial Price** | `0.10 USDC` | Starting mint rate (`100,000` in 6-decimal USDC) |
| **Creator Allocation** | `1,000 CAPV` | 0.1% minted at deployment |
| **Epoch Duration** | `30 days` | Interval between stochastic yield rolls |
| **Owner Grace Period** | `7 days` | Delay before permissionless `fallbackRollEpoch()` unlocks |
| **Redemption Fee** | `1.00%` (`100 bps`) | Retained in treasury to reward long-term holders |

---

## Project Structure

```text
capvault/
├── src/
│   └── CapVault.sol              # Core ERC-20, Aave V3 Adapter & Liquidity-Gated Vault
├── test/
│   ├── CapVault.t.sol            # Core unit tests & MockAavePool
│   ├── CapVault2.t.sol           # Stress tests, fuzzing & inflation attack resistance
│   ├── CapVault3.t.sol           # Black Swan crash & double-claim exploit tests
│   ├── CapVault4.t.sol           # Edge cases & multi-epoch dividend accumulation
│   ├── CapVault5.t.sol           # 10M user-space scalability & O(1) gas benchmarks
│   ├── CapVault6.t.sol           # Exit fee snowball & Diamond Hands mechanics
│   ├── CapVault7.t.sol           # 36-month compound interest & lifecycle transitions
│   ├── CapVault8.t.sol           # Unstoppable fallback & owner key loss resilience
│   ├── CapVault9.t.sol           # Macroeconomic cycles (FED, VIX, 2Y/10Y yield curve)
│   ├── CapVault10.t.sol          # Stateful Invariant Fuzzing (128,000 chaotic calls)
│   ├── CapVault11.t.sol          # Creator 1,000 CAPV allocation impact analysis
│   ├── CapVault12.t.sol          # Owner governance, anti-griefing & Multi-Sig tests
│   └── CapVault13.t.sol          # Autonomous Aave V3 yield adapter & aUSDC protection
├── script/
│   └── DeployCapVault.s.sol      # Deployment script for Base Sepolia & Base Mainnet
├── foundry.toml                  # Foundry & RPC endpoint configuration
├── LICENSE                       # MIT Open-Source License
├── README.md                     # Main protocol documentation
├── README_RS.md                  # Project vision & utility (Serbian)
└── README_EN.md                  # Project vision & utility (English)
```

---

## Getting Started (Local Development)

### Prerequisites
* [Foundry](https://getfoundry.sh) (`forge`, `cast`, `anvil`)

### Installation & Build
```bash
git clone https://github.com
cd "CapVault-Coin---CAPV"
forge install
forge build
```

### Running Tests
```bash
# Run full test suite (37 tests across 13 suites, including 128,000 invariant calls)
forge test -vvv

# Run fast unit & integration suite
forge test --no-match-contract "Invariant|TenMillion" -vvv
```

---

## Roadmap

- [x] Core `CapVault.sol` specification (Hard Cap, `0.10 USDC` initial rate, `redeem()` floor, two-phase yield)
- [x] Comprehensive Foundry unit & stateful invariant fuzz test suite (37 tests across 13 suites, 100% statement coverage)
- [x] Autonomous Aave V3 USDC yield adapter & permissionless `fallbackRollEpoch()` engine
- [x] Base Sepolia Testnet deployment (`0x186fA03341a653254C774F15386dAfE55fDf0AC1`)
- [ ] Public contract verification on BaseScan (`forge verify-contract`)
- [ ] Next.js + `wagmi` open-source frontend dashboard

---

## Disclaimer

*This software is provided "as is", without warranty of any kind, express or implied, under the MIT License. CapVault is an experimental, open-source decentralized protocol created for educational and research purposes. Users interact with the smart contracts directly on-chain at their own risk.*