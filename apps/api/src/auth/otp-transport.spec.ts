import { EventEmitter } from 'node:events';
import * as https from 'node:https';
import { createBoundOtpFetch } from './otp-transport';

jest.mock('node:https', () => ({ request: jest.fn() }));

describe('bound OTP transport', () => {
  afterEach(() => jest.clearAllMocks());

  it('binds only the requested interface and preserves HTTPS defaults and cancellation', async () => {
    const signal = new AbortController().signal;
    const req = Object.assign(new EventEmitter(), { end: jest.fn() });
    jest.mocked(https.request).mockImplementation(((_url: unknown, _options: unknown, callback: (res: unknown) => void) => {
      const res = Object.assign(new EventEmitter(), { statusCode: 200 });
      queueMicrotask(() => {
        callback(res);
        res.emit('data', Buffer.from('{"request_id":"synthetic","ttl_seconds":60}'));
        res.emit('end');
      });
      return req;
    }) as unknown as typeof https.request);
    const response = await createBoundOtpFetch('192.0.2.1')('https://otp.example.test/v1/otp/send', {
      method: 'POST', headers: { authorization: 'Bearer test-only' }, body: '{}', signal,
    });
    const options = jest.mocked(https.request).mock.calls[0]![1] as https.RequestOptions;
    expect(options.localAddress).toBe('192.0.2.1');
    expect(options.rejectUnauthorized).toBeUndefined();
    expect(options.signal).toBe(signal);
    expect(req.end).toHaveBeenCalledWith('{}');
    expect(await response.json()).toEqual({ request_id: 'synthetic', ttl_seconds: 60 });
  });

  it('rejects plaintext before making a request', async () => {
    await expect(createBoundOtpFetch('192.0.2.1')('http://otp.example.test')).rejects.toThrow('HTTPS');
    expect(https.request).not.toHaveBeenCalled();
  });

  it('propagates connection failure instead of retrying on another route', async () => {
    const req = Object.assign(new EventEmitter(), { end: jest.fn(() => queueMicrotask(() => req.emit('error', new Error('test failure')))) });
    jest.mocked(https.request).mockReturnValue(req as never);
    await expect(createBoundOtpFetch('192.0.2.1')('https://otp.example.test')).rejects.toThrow('test failure');
    expect(https.request).toHaveBeenCalledTimes(1);
  });
});
