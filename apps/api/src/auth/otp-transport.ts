import { request } from 'node:https';

/** Opt-in interface binding for OTP traffic on developer machines with a VPN. */
export function createBoundOtpFetch(localAddress: string): typeof fetch {
  return (async (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = new URL(String(input));
    if (url.protocol !== 'https:') {
      throw new Error('OTP transport requires HTTPS');
    }
    return new Promise<Response>((resolve, reject) => {
      const req = request(url, {
        method: init?.method,
        headers: init?.headers as Record<string, string>,
        localAddress,
        signal: init?.signal ?? undefined,
      }, (res) => {
        const chunks: Buffer[] = [];
        let length = 0;
        res.on('data', (chunk: Buffer) => {
          length += chunk.length;
          if (length > 65_536) {
            req.destroy(new Error('OTP response exceeds limit'));
            return;
          }
          chunks.push(chunk);
        });
        res.on('error', reject);
        res.on('end', () => {
          try {
            const status = res.statusCode ?? 502;
            const body = [204, 205, 304].includes(status)
              ? null : Buffer.concat(chunks).toString('utf8');
            resolve(new Response(body, { status }));
          } catch (error) {
            reject(error);
          }
        });
      });
      req.on('error', reject);
      req.end(init?.body as string | undefined);
    });
  }) as typeof fetch;
}
