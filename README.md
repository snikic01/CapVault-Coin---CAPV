# CapVault (`CAPV`)

> **Decentralized, Liquidity-Gated Treasury Protocol with Hard-Capped Supply and Stochastic Yield Epochs.**

[![License: MIT](https://shields.io)](https://opensource.org)
[![Solidity](https://shields.io)](https://soliditylang.org)
[![Foundry](https://shields.io)](https://getfoundry.sh)

**CapVault (`CAPV`)** is an open-source, non-custodial DeFi vault protocol designed to combine strict supply scarcity (`1,000,000 CAPV` hard cap) with 100% USDC treasury backing, guaranteed redemption floor protection, and a self-regulating yield distribution engine.

---

## Core Architecture & Mechanics

1. **Hard-Capped & Divisible Supply (`1,000,000 CAPV`)**
   * Standard ERC-20 token with **18 decimals** (divisible down to 10⁻¹⁸, similar to Satoshis in Bitcoin).
   * Maximum total supply is strictly capped at `1,000,000 CAPV` (`MAX_SUPPLY`), including a transparent `1,000 CAPV` (0.1%) creator allocation at deployment.
   * Starting mint price is anchored at **`0.10 USDC`** per `CAPV` and scales dynamically with treasury growth.

2. **100% Treasury Backing & Guaranteed Redemption (`redeem()`)**
   * Every `CAPV` minted is backed by USDC held inside the smart contract treasury.
   * Token holders can burn their `CAPV` at any time via `redeem()` to claim their proportional share of the underlying USDC treasury (minus a 1% redemption fee that remains in the vault to benefit remaining long-term holders).
   * This creates a mathematical price floor and arbitrage loop that prevents the token from collapsing to zero.

3. **Liquidity-Gated "Thermostat" (Yield Safety)**
   * Before any yield is distributed, the protocol checks the **Liquid Buffer** (excess USDC above the core principal).
   * If the reserve buffer falls below the safety threshold (`2%` above principal), yield distribution is automatically paused (`0%`) to protect principal solvency and DEX liquidity.

4. **Stochastic Epochs & Two-Phase Distribution**
   * Time is divided into 30-day epochs (`EPOCH_DURATION`). At the start of each epoch, a probabilistic check determines whether yield is active (~50% probability, averaging 6 active months per year) or accumulated into the reserve.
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
| **Redemption Fee** | `1.00%` (`100 bps`) | Retained in treasury to reward long-term holders |

---

## Project Structure

```text
capvault/
├── src/
│   └── CapVault.sol          # Core ERC-20 & Liquidity-Gated Vault smart contract
├── test/
│   └── CapVault.t.sol        # Unit and fuzz tests (Foundry)
├── script/
│   └── DeployCapVault.s.sol  # Deployment scripts for Testnet / Mainnet
├── foundry.toml              # Foundry configuration
├── LICENSE                   # MIT Open-Source License
└── README.md                 # Protocol documentation
```

---

## Getting Started (Local Development)

### Prerequisites
* [Foundry](https://getfoundry.sh) (`forge`, `cast`, `anvil`)

### Installation & Build
```bash
# Clone the repository
git clone https://github.com
cd capvault

# Install OpenZeppelin dependencies
forge install OpenZeppelin/openzeppelin-contracts

# Compile contracts
forge build
```

### Running Tests
```bash
forge test -vvv
```

---

## Roadmap

- [x] Core `CapVault.sol` specification (Hard Cap, `0.10 USDC` initial rate, `redeem()` floor, two-phase yield)
- [ ] Comprehensive Foundry unit & invariant fuzz test suite
- [ ] Yield adapter integration (Aave V3 USDC lending pool) & Chainlink VRF
- [ ] Base Sepolia Testnet deployment & contract verification
- [ ] Next.js + `wagmi` open-source frontend dashboard

---

## Disclaimer

*This software is provided "as is", without warranty of any kind, express or implied, under the MIT License. CapVault is an experimental, open-source decentralized protocol created for educational and research purposes. Users interact with the smart contracts directly on-chain at their own risk.*