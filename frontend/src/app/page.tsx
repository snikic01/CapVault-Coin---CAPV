"use client";

import { useState, useEffect, useCallback } from "react";
import { createWalletClient, custom, formatUnits, parseUnits } from "viem";
import { baseSepolia } from "viem/chains";
import {
  CAPVAULT_ADDRESS,
  CAPVAULT_ABI,
  TESTNET_USDC_ADDRESS,
  ERC20_ABI,
  EXPLORER_URL,
  publicClient,
} from "@/lib/capvault";

interface Eip1193Provider {
  request: (args: { method: string; params?: unknown[] }) => Promise<unknown>;
  on?: (event: string, listener: (...args: unknown[]) => void) => void;
  removeListener?: (event: string, listener: (...args: unknown[]) => void) => void;
}

declare global {
  interface Window {
    ethereum?: Eip1193Provider;
  }
}

const BASE_SEPOLIA_HEX = "0x14a34"; // 84532
const CAP_SUPPLY = 1_000_000n * 10n ** 18n;

function safeParseUnits(value: string, decimals: number): bigint | null {
  const trimmed = value.trim();
  if (!trimmed || Number(trimmed) <= 0) return null;
  try {
    return parseUnits(trimmed, decimals);
  } catch {
    return null;
  }
}

function formatAmount(raw: bigint, decimals: number, fractionDigits = 2): string {
  const num = Number(formatUnits(raw, decimals));
  if (!Number.isFinite(num)) return "0";
  return num.toLocaleString("en-US", {
    minimumFractionDigits: fractionDigits,
    maximumFractionDigits: fractionDigits,
  });
}

export default function CapVaultDashboard() {
  const [account, setAccount] = useState<`0x${string}` | null>(null);
  const [price, setPrice] = useState<bigint>(100000n);
  const [treasury, setTreasury] = useState<bigint>(0n);
  const [buffer, setBuffer] = useState<bigint>(0n);
  const [supply, setSupply] = useState<bigint>(1000n * 10n ** 18n);
  const [epoch, setEpoch] = useState<bigint>(0n);

  const [userCapv, setUserCapv] = useState<bigint>(0n);
  const [userUsdc, setUserUsdc] = useState<bigint>(0n);
  const [allowance, setAllowance] = useState<bigint>(0n);

  const [buyInput, setBuyInput] = useState("");
  const [redeemInput, setRedeemInput] = useState("");
  const [status, setStatus] = useState<string>("");
  const [txHash, setTxHash] = useState<string>("");
  const [loading, setLoading] = useState(false);

  const loadProtocolData = useCallback(async () => {
    try {
      const [p, t, b, s, e] = await Promise.all([
        publicClient.readContract({
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "getCurrentPrice",
        }),
        publicClient.readContract({
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "totalTreasuryUsdc",
        }),
        publicClient.readContract({
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "getLiquidBuffer",
        }),
        publicClient.readContract({
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "totalSupply",
        }),
        publicClient.readContract({
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "currentEpoch",
        }),
      ]);

      setPrice(p);
      setTreasury(t);
      setBuffer(b);
      setSupply(s);
      setEpoch(e);

      if (account) {
        const [capvBal, usdcBal, allow] = await Promise.all([
          publicClient.readContract({
            address: CAPVAULT_ADDRESS,
            abi: CAPVAULT_ABI,
            functionName: "balanceOf",
            args: [account],
          }),
          publicClient.readContract({
            address: TESTNET_USDC_ADDRESS,
            abi: ERC20_ABI,
            functionName: "balanceOf",
            args: [account],
          }),
          publicClient.readContract({
            address: TESTNET_USDC_ADDRESS,
            abi: ERC20_ABI,
            functionName: "allowance",
            args: [account, CAPVAULT_ADDRESS],
          }),
        ]);

        setUserCapv(capvBal);
        setUserUsdc(usdcBal);
        setAllowance(allow);
      }
    } catch (err) {
      console.error("Read error:", err);
      setStatus("Failed to load protocol data from Base Sepolia.");
    }
  }, [account]);

  useEffect(() => {
    loadProtocolData();
  }, [loadProtocolData]);

  useEffect(() => {
    const provider = window.ethereum;
    if (!provider?.on) return;

    const handleAccountsChanged = (...args: unknown[]) => {
      const accounts = args[0] as string[] | undefined;
      if (!accounts || accounts.length === 0) {
        setAccount(null);
      } else {
        setAccount(accounts[0] as `0x${string}`);
      }
    };

    const handleChainChanged = (...args: unknown[]) => {
      const chainId = args[0] as string | undefined;
      if (chainId && chainId.toLowerCase() !== BASE_SEPOLIA_HEX) {
        setStatus("Please switch your wallet network to Base Sepolia.");
      } else {
        setStatus("");
        loadProtocolData();
      }
    };

    provider.on("accountsChanged", handleAccountsChanged);
    provider.on("chainChanged", handleChainChanged);

    return () => {
      provider.removeListener?.("accountsChanged", handleAccountsChanged);
      provider.removeListener?.("chainChanged", handleChainChanged);
    };
  }, [loadProtocolData]);

  const ensureBaseSepolia = async (provider: Eip1193Provider) => {
    const currentChainId = (await provider.request({
      method: "eth_chainId",
    })) as string;

    if (currentChainId?.toLowerCase() !== BASE_SEPOLIA_HEX) {
      await provider.request({
        method: "wallet_switchEthereumChain",
        params: [{ chainId: BASE_SEPOLIA_HEX }],
      });
    }
  };

  const connectWallet = async () => {
    if (!window.ethereum) {
      setStatus("Please install MetaMask or Rabby Wallet extension.");
      return;
    }
    try {
      const accounts = (await window.ethereum.request({
        method: "eth_requestAccounts",
      })) as string[];

      if (!accounts || accounts.length === 0) {
        setStatus("No wallet account selected.");
        return;
      }

      await ensureBaseSepolia(window.ethereum);
      setAccount(accounts[0] as `0x${string}`);
      setStatus("");
    } catch (err: unknown) {
      const error = err as { shortMessage?: string; message?: string };
      setStatus(error?.shortMessage || error?.message || "Wallet connection failed");
    }
  };

  const getWalletClient = () => {
    if (!window.ethereum) {
      throw new Error("Wallet provider not found");
    }
    return createWalletClient({
      chain: baseSepolia,
      transport: custom(window.ethereum),
    });
  };

  const parsedBuyUsdc = safeParseUnits(buyInput, 6);
  const parsedRedeemCapv = safeParseUnits(redeemInput, 18);

  const hasEnoughUsdc = parsedBuyUsdc !== null && userUsdc >= parsedBuyUsdc;
  const needsApproval =
    parsedBuyUsdc !== null && parsedBuyUsdc > 0n && allowance < parsedBuyUsdc;
  const hasEnoughCapv = parsedRedeemCapv !== null && userCapv >= parsedRedeemCapv;

  const executeTx = async (
    label: string,
    fn: () => Promise<`0x${string}`>,
    onSuccess?: () => void
  ) => {
    if (!window.ethereum) {
      setStatus("Wallet provider not found.");
      return;
    }

    setLoading(true);
    setTxHash("");
    setStatus(`${label} — confirm in wallet...`);

    try {
      await ensureBaseSepolia(window.ethereum);
      const hash = await fn();
      setTxHash(hash);
      setStatus("Waiting for Base Sepolia block confirmation...");
      await publicClient.waitForTransactionReceipt({ hash });
      setStatus(`${label} confirmed!`);
      onSuccess?.();
      await loadProtocolData();
    } catch (err: unknown) {
      const error = err as { shortMessage?: string; message?: string };
      setStatus(error?.shortMessage || error?.message || "Transaction failed");
    } finally {
      setLoading(false);
    }
  };

  const handleApprove = () => {
    if (!account || !parsedBuyUsdc) return;
    executeTx("Approve USDC", () =>
      getWalletClient().writeContract({
        account,
        address: TESTNET_USDC_ADDRESS,
        abi: ERC20_ABI,
        functionName: "approve",
        args: [CAPVAULT_ADDRESS, parsedBuyUsdc],
      })
    );
  };

  const handleBuy = () => {
    if (!account || !parsedBuyUsdc) return;
    executeTx(
      "Buy CAPV",
      () =>
        getWalletClient().writeContract({
          account,
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "buy",
          args: [parsedBuyUsdc],
        }),
      () => setBuyInput("")
    );
  };

  const handleRedeem = () => {
    if (!account || !parsedRedeemCapv) return;
    executeTx(
      "Redeem CAPV",
      () =>
        getWalletClient().writeContract({
          account,
          address: CAPVAULT_ADDRESS,
          abi: CAPVAULT_ABI,
          functionName: "redeem",
          args: [parsedRedeemCapv],
        }),
      () => setRedeemInput("")
    );
  };

  const handleClaim = () => {
    if (!account) return;
    executeTx("Claim USDC Dividend", () =>
      getWalletClient().writeContract({
        account,
        address: CAPVAULT_ADDRESS,
        abi: CAPVAULT_ABI,
        functionName: "claimUsdcDividend",
      })
    );
  };

  return (
    <main className="min-h-screen bg-slate-950 text-slate-100 px-4 py-8">
      <div className="max-w-5xl mx-auto space-y-8">
        <header className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4 border-b border-slate-800 pb-6">
          <div>
            <div className="flex items-center gap-3">
              <h1 className="text-3xl font-bold tracking-tight text-white">
                CapVault <span className="text-blue-400">(CAPV)</span>
              </h1>
              <span className="text-xs font-medium px-2.5 py-1 rounded-full bg-blue-500/10 text-blue-400 border border-blue-500/20">
                Base Sepolia Live
              </span>
            </div>
            <p className="text-slate-400 text-sm mt-1">
              Hard-Capped 1,000,000 Supply • 100% Aave V3 USDC Treasury • A-Vista Redemption
            </p>
          </div>

          <div className="flex items-center gap-3">
            <button
              type="button"
              onClick={loadProtocolData}
              disabled={loading}
              className="px-3 py-2 text-xs font-medium rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition disabled:opacity-50"
            >
              Refresh
            </button>
            {account ? (
              <div className="flex items-center gap-2 bg-slate-900 border border-slate-800 px-4 py-2 rounded-xl">
                <span className="w-2 h-2 rounded-full bg-emerald-400" />
                <span className="text-sm font-mono text-slate-200">
                  {account.slice(0, 6)}...{account.slice(-4)}
                </span>
                <button
                  type="button"
                  onClick={() => setAccount(null)}
                  className="ml-2 text-xs text-rose-400 hover:text-rose-300"
                >
                  Disconnect
                </button>
              </div>
            ) : (
              <button
                type="button"
                onClick={connectWallet}
                className="px-5 py-2.5 rounded-xl bg-blue-600 hover:bg-blue-500 font-semibold text-sm text-white shadow-lg shadow-blue-600/20 transition"
              >
                Connect Wallet
              </button>
            )}
          </div>
        </header>

        <section className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Current Floor Price
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              ${formatAmount(price, 6, 4)}{" "}
              <span className="text-sm font-normal text-slate-400">USDC</span>
            </p>
            <p className="text-xs text-emerald-400 mt-1">Guaranteed on-chain floor</p>
          </div>

          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Total Treasury (Aave V3)
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              ${formatAmount(treasury, 6, 2)}{" "}
              <span className="text-sm font-normal text-slate-400">USDC</span>
            </p>
            <p className="text-xs text-slate-400 mt-1">
              Liquid Buffer: ${formatAmount(buffer, 6, 2)}
            </p>
          </div>

          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Circulating Supply
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              {formatAmount(supply, 18, 0)}{" "}
              <span className="text-sm font-normal text-slate-400">/ 1M</span>
            </p>
            <p className="text-xs text-blue-400 mt-1">
              {supply >= CAP_SUPPLY
                ? "Phase 2: Pure USDC Dividends"
                : "Phase 1: Compounding Growth"}
            </p>
          </div>

          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Current Epoch
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              Epoch #{epoch.toString()}
            </p>
            <p className="text-xs text-slate-400 mt-1">30-day stochastic cycle</p>
          </div>
        </section>

        {account && (
          <section className="bg-slate-900/60 border border-slate-800 rounded-2xl p-5 flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
            <div>
              <h2 className="text-sm font-semibold text-slate-300">
                Your Wallet Balances
              </h2>
              <div className="flex flex-wrap gap-6 mt-2">
                <div>
                  <span className="text-xs text-slate-400 block">
                    CAPV Balance
                  </span>
                  <span className="text-xl font-bold text-white">
                    {formatAmount(userCapv, 18, 2)} CAPV
                  </span>
                </div>
                <div>
                  <span className="text-xs text-slate-400 block">
                    Testnet USDC Balance
                  </span>
                  <span className="text-xl font-bold text-emerald-400">
                    {formatAmount(userUsdc, 6, 2)} USDC
                  </span>
                </div>
              </div>
            </div>
            <button
              type="button"
              onClick={handleClaim}
              disabled={loading}
              className="px-4 py-2.5 rounded-xl bg-emerald-600/20 hover:bg-emerald-600/30 border border-emerald-500/30 text-emerald-300 text-sm font-medium transition disabled:opacity-50"
            >
              Claim USDC Dividend
            </button>
          </section>
        )}

        <section className="grid grid-cols-1 md:grid-cols-2 gap-6">
          <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 space-y-4">
            <div>
              <h3 className="text-lg font-semibold text-white">Buy CAPV</h3>
              <p className="text-xs text-slate-400 mt-1">
                Deposit USDC into the vault. 100% is supplied automatically to Aave V3.
              </p>
            </div>
            <div>
              <label
                htmlFor="buy-usdc-input"
                className="text-xs text-slate-400 block mb-1.5"
              >
                Amount (USDC)
              </label>
              <input
                id="buy-usdc-input"
                type="text"
                inputMode="decimal"
                placeholder="e.g. 100"
                value={buyInput}
                onChange={(e) => setBuyInput(e.target.value)}
                className="w-full bg-slate-950 border border-slate-800 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-blue-500"
              />
              {account && parsedBuyUsdc !== null && !hasEnoughUsdc && (
                <p className="text-xs text-rose-400 mt-1">
                  Insufficient USDC balance.
                </p>
              )}
            </div>

            {!account ? (
              <button
                type="button"
                onClick={connectWallet}
                className="w-full py-3 rounded-xl bg-slate-800 text-slate-300 font-medium text-sm"
              >
                Connect Wallet to Buy
              </button>
            ) : needsApproval ? (
              <button
                type="button"
                onClick={handleApprove}
                disabled={loading || !hasEnoughUsdc}
                className="w-full py-3 rounded-xl bg-amber-600 hover:bg-amber-500 text-white font-semibold text-sm transition disabled:opacity-50"
              >
                {loading ? "Processing..." : "1. Approve USDC"}
              </button>
            ) : (
              <button
                type="button"
                onClick={handleBuy}
                disabled={loading || parsedBuyUsdc === null || !hasEnoughUsdc}
                className="w-full py-3 rounded-xl bg-blue-600 hover:bg-blue-500 text-white font-semibold text-sm transition disabled:opacity-50"
              >
                {loading ? "Processing..." : "Buy CAPV"}
              </button>
            )}
          </div>

          <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 space-y-4">
            <div>
              <h3 className="text-lg font-semibold text-white">
                Redeem CAPV (A-Vista)
              </h3>
              <p className="text-xs text-slate-400 mt-1">
                Burn CAPV at any time to withdraw proportional USDC (1% fee stays in vault).
              </p>
            </div>
            <div>
              <label
                htmlFor="redeem-capv-input"
                className="text-xs text-slate-400 block mb-1.5"
              >
                Amount (CAPV)
              </label>
              <input
                id="redeem-capv-input"
                type="text"
                inputMode="decimal"
                placeholder="e.g. 500"
                value={redeemInput}
                onChange={(e) => setRedeemInput(e.target.value)}
                className="w-full bg-slate-950 border border-slate-800 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-blue-500"
              />
              {account && parsedRedeemCapv !== null && !hasEnoughCapv && (
                <p className="text-xs text-rose-400 mt-1">
                  Insufficient CAPV balance.
                </p>
              )}
            </div>

            {!account ? (
              <button
                type="button"
                onClick={connectWallet}
                className="w-full py-3 rounded-xl bg-slate-800 text-slate-300 font-medium text-sm"
              >
                Connect Wallet to Redeem
              </button>
            ) : (
              <button
                type="button"
                onClick={handleRedeem}
                disabled={loading || parsedRedeemCapv === null || !hasEnoughCapv}
                className="w-full py-3 rounded-xl bg-slate-800 hover:bg-slate-700 border border-slate-700 text-white font-semibold text-sm transition disabled:opacity-50"
              >
                {loading ? "Processing..." : "Redeem for USDC"}
              </button>
            )}
          </div>
        </section>

        {(status || txHash) && (
          <div className="bg-slate-900 border border-blue-500/30 rounded-xl p-4 text-xs flex items-center justify-between gap-4">
            <span className="text-slate-300">{status}</span>
            {txHash && (
              <a
                href={`${EXPLORER_URL}/tx/${txHash}`}
                target="_blank"
                rel="noreferrer"
                className="text-blue-400 underline font-mono shrink-0"
              >
                View on BaseScan
              </a>
            )}
          </div>
        )}

        <footer className="border-t border-slate-800 pt-6 text-center text-xs text-slate-500">
          Verified Contract:{" "}
          <a
            href={`${EXPLORER_URL}/address/${CAPVAULT_ADDRESS}`}
            target="_blank"
            rel="noreferrer"
            className="text-slate-400 hover:text-white font-mono underline"
          >
            {CAPVAULT_ADDRESS}
          </a>
        </footer>
      </div>
    </main>
  );
}