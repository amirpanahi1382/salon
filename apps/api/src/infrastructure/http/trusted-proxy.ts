import { normalizeIpAddress, type AppConfig } from '@salon/config';

/** Express uses this trust function for req.ip and request throttling. */
export function trustedProxy(config: Pick<AppConfig, 'TRUSTED_PROXY_HOPS' | 'TRUSTED_PROXY_IPS'>) {
  const addresses = new Set(config.TRUSTED_PROXY_IPS);
  return (address: string, hop: number): boolean =>
    hop < config.TRUSTED_PROXY_HOPS && addresses.has(normalizeIpAddress(address) ?? '');
}
