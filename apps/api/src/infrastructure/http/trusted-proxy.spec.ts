import { trustedProxy } from './trusted-proxy';

describe('trusted reverse proxy', () => {
  it('trusts only the configured immediate proxy, including mapped IPv4', () => {
    const trust = trustedProxy({ TRUSTED_PROXY_HOPS: 1, TRUSTED_PROXY_IPS: ['172.30.0.10'] });
    expect(trust('172.30.0.10', 0)).toBe(true);
    expect(trust('::ffff:172.30.0.10', 0)).toBe(true);
    expect(trust('172.30.0.11', 0)).toBe(false);
    expect(trust('172.30.0.10', 1)).toBe(false);
    expect(trustedProxy({TRUSTED_PROXY_HOPS:0,TRUSTED_PROXY_IPS:[]})('172.30.0.10',0)).toBe(false);
  });
});

describe('Express client IP through a trusted proxy', () => {
  it('uses the rightmost forwarded client and ignores spoofing by an untrusted peer', async () => {
    const express = (await import('express')).default;
    const request = (await import('supertest')).default;
    for (const trusted of [true, false]) {
      const app = express();
      app.set('trust proxy', trustedProxy({TRUSTED_PROXY_HOPS:1, TRUSTED_PROXY_IPS:[trusted ? '127.0.0.1' : '172.30.0.10']}));
      app.get('/', (req, res) => res.json({ip:req.ip}));
      const result = await request(app).get('/').set('X-Forwarded-For','203.0.113.66, 198.51.100.10').expect(200);
      if (trusted) expect(result.body.ip).toBe('198.51.100.10');
      else expect(result.body.ip).toMatch(/127.0.0.1/);
    }
  });
});
