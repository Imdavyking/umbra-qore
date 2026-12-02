import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import {
  createWalletClient,
  custom,
  type Address,
  type WalletClient,
} from "viem";
import {
  addQoreChainNetwork,
  discoverEvmProviders,
  requestAccounts,
  switchChain,
  type Eip1193Provider,
  type Eip6963ProviderDetail,
} from "@qorechain/evm";
import { CHAIN, EVM_CHAIN_ID, NETWORK } from "./config";

type Provider = Eip1193Provider & {
  on?: (ev: string, fn: (...a: any[]) => void) => void;
  removeListener?: (ev: string, fn: (...a: any[]) => void) => void;
};

interface WalletCtx {
  address?: Address;
  walletClient?: WalletClient;
  providerName?: string;
  chainOk: boolean;
  connecting: boolean;
  wallets: Eip6963ProviderDetail[];
  connect: (detail?: Eip6963ProviderDetail) => Promise<void>;
  disconnect: () => void;
  ensureChain: () => Promise<void>;
}

const Ctx = createContext<WalletCtx | null>(null);
const LAST = "umbra:last-wallet";

const rpc = (p: Provider, method: string, params: unknown[] = []) =>
  (p as any).request({ method, params }) as Promise<any>;

export function WalletProvider({ children }: { children: ReactNode }) {
  const [wallets, setWallets] = useState<Eip6963ProviderDetail[]>([]);
  const [provider, setProvider] = useState<Provider>();
  const [providerName, setProviderName] = useState<string>();
  const [address, setAddress] = useState<Address>();
  const [chainOk, setChainOk] = useState(false);
  const [connecting, setConnecting] = useState(false);
  const cleanup = useRef<() => void>(() => {});

  const ensureChainFor = useCallback(async (p: Provider) => {
    const hex = await rpc(p, "eth_chainId");
    if (Number(hex) === EVM_CHAIN_ID) return setChainOk(true);
    try {
      await switchChain(p, EVM_CHAIN_ID);
    } catch {
      // Register the network with explicit EIP-3085 params (works in wallets where the SDK helper doesn't)
      try {
        await rpc(p, "wallet_addEthereumChain", [
          {
            chainId: "0x" + EVM_CHAIN_ID.toString(16),
            chainName: CHAIN.name,
            nativeCurrency: CHAIN.nativeCurrency,
            rpcUrls: [NETWORK.endpoints.evmRpc],
            blockExplorerUrls: NETWORK.explorerUrl
              ? [NETWORK.explorerUrl]
              : undefined,
          },
        ]);
      } catch {
        await addQoreChainNetwork(
          p,
          {
            endpoints: {
              evmRpc: NETWORK.endpoints.evmRpc,
              evmWs: NETWORK.endpoints.evmWs,
            },
            coin: NETWORK.coin,
          } as any,
          { chainId: EVM_CHAIN_ID, blockExplorerUrl: NETWORK.explorerUrl },
        );
      }
      await switchChain(p, EVM_CHAIN_ID);
    }
    setChainOk(Number(await rpc(p, "eth_chainId")) === EVM_CHAIN_ID);
  }, []);

  // Some wallets (e.g. QoreX) refuse dApp-initiated switching and emit no chainChanged:
  // poll eth_chainId while on the wrong network so the UI recovers once the user switches in the wallet.
  useEffect(() => {
    if (!provider || !address || chainOk) return;
    const id = setInterval(async () => {
      try {
        if (Number(await rpc(provider, "eth_chainId")) === EVM_CHAIN_ID)
          setChainOk(true);
      } catch {
        /* wallet busy */
      }
    }, 2500);
    return () => clearInterval(id);
  }, [provider, address, chainOk]);

  const attach = useCallback(
    async (p: Provider, name: string, accounts: Address[]) => {
      cleanup.current();
      setProvider(p);
      setProviderName(name);
      setAddress(accounts[0]);
      try {
        await ensureChainFor(p);
      } catch (e) {
        console.warn("chain switch failed", e);
        setChainOk(false);
      }
      const onAccounts = (a: Address[]) => setAddress(a[0]);
      const onChain = (id: string) => setChainOk(Number(id) === EVM_CHAIN_ID);
      p.on?.("accountsChanged", onAccounts);
      p.on?.("chainChanged", onChain);
      cleanup.current = () => {
        p.removeListener?.("accountsChanged", onAccounts);
        p.removeListener?.("chainChanged", onChain);
      };
    },
    [ensureChainFor],
  );

  // discover wallets (EIP-6963) and silently resume the last one
  useEffect(() => {
    let alive = true;
    (async () => {
      let found = await discoverEvmProviders(400).catch(() => []);
      const injected = (window as any).ethereum as Provider | undefined;
      if (!found.length && injected) {
        found = [
          {
            info: {
              uuid: "injected",
              name: "Browser wallet",
              icon: "",
              rdns: "injected",
            },
            provider: injected,
          },
        ];
      }
      if (!alive) return;
      setWallets(found);
      const last = localStorage.getItem(LAST);
      const pick = found.find((w) => w.info.rdns === last);
      if (pick) {
        const accts = (await rpc(
          pick.provider as Provider,
          "eth_accounts",
        ).catch(() => [])) as Address[];
        if (alive && accts.length)
          await attach(pick.provider as Provider, pick.info.name, accts);
      }
    })();
    return () => {
      alive = false;
      cleanup.current();
    };
  }, [attach]);

  const connect = useCallback(
    async (detail?: Eip6963ProviderDetail) => {
      const d = detail ?? wallets[0];
      if (!d)
        throw new Error(
          "No EVM wallet found. Install the QoreX wallet or MetaMask.",
        );
      setConnecting(true);
      try {
        const accts = await requestAccounts(d.provider);
        localStorage.setItem(LAST, d.info.rdns);
        await attach(d.provider as Provider, d.info.name, accts);
      } finally {
        setConnecting(false);
      }
    },
    [wallets, attach],
  );

  const disconnect = useCallback(() => {
    cleanup.current();
    localStorage.removeItem(LAST);
    setAddress(undefined);
    setProvider(undefined);
    setChainOk(false);
  }, []);

  const walletClient = useMemo(
    () =>
      provider && address
        ? createWalletClient({
            account: address,
            chain: CHAIN,
            transport: custom(provider as any),
          })
        : undefined,
    [provider, address],
  );

  const ensureChain = useCallback(async () => {
    if (!provider) return;
    try {
      await ensureChainFor(provider);
    } catch {
      throw new Error(
        `${providerName ?? "Your wallet"} won't switch networks from a website. Open the wallet and switch to QoreChain ${NETWORK.chainId} (EVM chain ${EVM_CHAIN_ID}, RPC ${NETWORK.endpoints.evmRpc}) yourself — this page updates automatically.`,
      );
    }
    if (Number(await rpc(provider, "eth_chainId")) !== EVM_CHAIN_ID)
      throw new Error(
        "Still on the wrong network — switch to QoreChain in your wallet.",
      );
  }, [provider, providerName, ensureChainFor]);

  return (
    <Ctx.Provider
      value={{
        address,
        walletClient,
        providerName,
        chainOk,
        connecting,
        wallets,
        connect,
        disconnect,
        ensureChain,
      }}
    >
      {children}
    </Ctx.Provider>
  );
}

export function useWallet() {
  const c = useContext(Ctx);
  if (!c) throw new Error("useWallet outside WalletProvider");
  return c;
}
